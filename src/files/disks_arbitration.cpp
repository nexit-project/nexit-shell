// Disks on nexit: diskarbitrationd knows them and mounts new ones in /Volumes.
#include "disks.h"
#include "file_entry.h"

#include <DiskArbitration/DiskArbitration.h>
#include <DiskArbitration/DiskArbitrationPrivate.h>
#include <dispatch/dispatch.h>

#include <QCoreApplication>
#include <QFile>
#include <QMap>

#include <algorithm>
#include <cerrno>
#include <climits>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

/// Owns what a function with "Create" or "Copy" in its name gives.
struct Release {
    void operator()(CFTypeRef r) const { CFRelease(r); }
};
template<class T> using Ref = std::unique_ptr<std::remove_pointer_t<T>, Release>;

/// What is known of a disk, or of a volume on it.
struct Disk {
    Volume volume;
    QString unit; ///< The whole disk.
    bool external = false;
};

/// An error of the kernel, as diskarbitrationd passes it on (<mach/error.h>).
constexpr quint32 kernelError(int error) { return 3u << 14 | static_cast<quint32>(error); }

QString toString(CFStringRef s)
{
    const CFIndex most = CFStringGetMaximumSizeForEncoding(CFStringGetLength(s), kCFStringEncodingUTF8) + 1;
    QByteArray out(most, Qt::Uninitialized);
    return CFStringGetCString(s, out.data(), most, kCFStringEncodingUTF8) ? QString::fromUtf8(out.constData()) : QString();
}

CFTypeRef value(CFDictionaryRef d, CFStringRef key) { return CFDictionaryGetValue(d, key); }

QString text(CFDictionaryRef d, CFStringRef key)
{
    const auto s = static_cast<CFStringRef>(value(d, key));
    return s && CFGetTypeID(s) == CFStringGetTypeID() ? toString(s).trimmed() : QString();
}

bool yes(CFDictionaryRef d, CFStringRef key)
{
    const auto b = static_cast<CFBooleanRef>(value(d, key));
    return b && CFGetTypeID(b) == CFBooleanGetTypeID() && CFBooleanGetValue(b);
}

qint64 number(CFDictionaryRef d, CFStringRef key)
{
    qint64 n = 0;
    if (const auto v = static_cast<CFNumberRef>(value(d, key)); v && CFGetTypeID(v) == CFNumberGetTypeID()) CFNumberGetValue(v, kCFNumberSInt64Type, &n);
    return n;
}

QString mountPath(CFDictionaryRef d)
{
    const auto url = static_cast<CFURLRef>(value(d, kDADiskDescriptionVolumePathKey));
    char path[PATH_MAX];
    if (!url || !CFURLGetFileSystemRepresentation(url, true, reinterpret_cast<UInt8 *>(path), sizeof path)) return {};
    QString out = QFile::decodeName(path);
    while (out.size() > 1 && out.endsWith(u'/')) out.chop(1);
    return out;
}

/// Nothing if it holds no files that could be shown.
std::optional<Disk> read(DADiskRef disk)
{
    const Ref<CFDictionaryRef> d(DADiskCopyDescription(disk));
    const char *bsd = DADiskGetBSDName(disk);
    if (!d || !bsd || !yes(d.get(), kDADiskDescriptionVolumeMountableKey)) return std::nullopt;
    Disk out;
    out.volume.device = QString::fromUtf8(bsd);
    out.volume.path = mountPath(d.get());
    out.external = yes(d.get(), kDADiskDescriptionMediaRemovableKey) || yes(d.get(), kDADiskDescriptionMediaEjectableKey)
        || (value(d.get(), kDADiskDescriptionDeviceInternalKey) && !yes(d.get(), kDADiskDescriptionDeviceInternalKey));
    out.unit = out.volume.device;
    if (const Ref<DADiskRef> whole(DADiskCopyWholeDisk(disk)); whole)
        if (const char *name = DADiskGetBSDName(whole.get())) out.unit = QString::fromUtf8(name);
    QString name = text(d.get(), kDADiskDescriptionVolumeNameKey);
    if (name.isEmpty()) name = (text(d.get(), kDADiskDescriptionDeviceVendorKey) + u' ' + text(d.get(), kDADiskDescriptionDeviceModelKey)).trimmed();
    if (name.isEmpty()) name = formatSize(number(d.get(), kDADiskDescriptionMediaSizeKey)) + u" disk"_s;
    out.volume.name = name;
    return out;
}

QString words(DADissenterRef why, const QString &name)
{
    switch (static_cast<quint32>(DADissenterGetStatus(why))) {
    case static_cast<quint32>(kDAReturnBusy):
    case kernelError(EBUSY): return u"“%1” is in use. Close the files and programs that use it, then try again."_s.arg(name);
    case static_cast<quint32>(kDAReturnNotPrivileged):
    case static_cast<quint32>(kDAReturnNotPermitted): return u"You are not allowed to do that with “%1”."_s.arg(name);
    default: break;
    }
    const CFStringRef said = DADissenterGetStatusString(why);
    return said ? toString(said) : u"That did not work with “%1”."_s.arg(name);
}

/// Goes to the service and comes back on its queue.
struct Request {
    Answer<DiskSource::Result> answer;
    QString name;
    bool eject = false;
    Ref<DADiskRef> whole;

    /// The answer is for the GUI thread. Ends the request.
    void end(DiskSource::Result r)
    {
        QMetaObject::invokeMethod(qApp, [answer = answer, r = std::move(r)] { answer.give(r); }, Qt::QueuedConnection);
        delete this;
    }
};

class Arbitration final : public DiskSource {
public:
    explicit Arbitration(DASessionRef session) : m_session(session), m_queue(dispatch_queue_create("org.nexit.klara.disks", nullptr))
    {
        DARegisterDiskAppearedCallback(session, nullptr, [](DADiskRef d, void *self) { tell(self, d, true); }, this);
        DARegisterDiskDescriptionChangedCallback(session, nullptr, nullptr, [](DADiskRef d, CFArrayRef, void *self) { tell(self, d, true); }, this);
        DARegisterDiskDisappearedCallback(session, nullptr, [](DADiskRef d, void *self) { tell(self, d, false); }, this);
        DASessionSetDispatchQueue(session, m_queue);
        DASessionKeepAlive(session, m_queue);
    }
    ~Arbitration() override
    {
        DASessionSetDispatchQueue(m_session.get(), nullptr);
        // What is running on the queue still uses this.
        dispatch_sync_f(m_queue, nullptr, [](void *) {});
        m_session.reset();
        dispatch_release(m_queue);
    }

    QList<Volume> volumes() const override
    {
        QList<Volume> out;
        for (const auto &d : m_disks) {
            Volume v = d.volume;
            // Of the disks in the computer only what is mounted beside the system.
            if (!d.external && !v.path.startsWith("/Volumes/"_L1)) continue;
            if (!v.path.isEmpty() && !v.path.startsWith("/Volumes/"_L1)) continue;
            v.disk = d.unit;
            v.ejects = d.external;
            out << v;
        }
        return out;
    }

    Answer<Result> mount(const QString &device) override
    {
        const auto disk = diskOf(device);
        auto *r = new Request{.name = m_disks.value(device).volume.name};
        const auto answer = r->answer;
        if (!disk) r->end({{}, u"“%1” is not there any more."_s.arg(r->name)});
        else DADiskMount(disk.get(), nullptr, kDADiskMountOptionDefault, &mounted, r);
        return answer;
    }

    Answer<Result> eject(const QString &device) override
    {
        const auto known = m_disks.value(device);
        auto *r = new Request{.name = known.volume.name, .eject = true, .whole = diskOf(known.unit)};
        const auto answer = r->answer;
        if (!r->whole) {
            r->end({{}, u"“%1” is not there any more."_s.arg(r->name)});
        } else if (std::ranges::none_of(m_disks, [&](const Disk &d) { return d.unit == known.unit && !d.volume.path.isEmpty(); })) {
            DADiskEject(r->whole.get(), kDADiskEjectOptionDefault, &ejected, r);
        } else {
            DADiskUnmount(r->whole.get(), kDADiskUnmountOptionWhole, &unmounted, r);
        }
        return answer;
    }

private:
    Ref<DADiskRef> diskOf(const QString &device) const
    {
        return Ref<DADiskRef>(device.isEmpty() ? nullptr : DADiskCreateFromBSDName(nullptr, m_session.get(), device.toUtf8().constData()));
    }

    /// On the queue: news of a disk, for the GUI thread.
    static void tell(void *context, DADiskRef disk, bool there)
    {
        auto *self = static_cast<Arbitration *>(context);
        const char *bsd = DADiskGetBSDName(disk);
        if (!bsd) return;
        QMetaObject::invokeMethod(self, [self, device = QString::fromUtf8(bsd), now = there ? read(disk) : std::nullopt] {
            if (now) self->m_disks[device] = *now;
            else if (!self->m_disks.remove(device)) return;
            emit self->changed();
        }, Qt::QueuedConnection);
    }

    static void mounted(DADiskRef disk, DADissenterRef why, void *context)
    {
        auto *r = static_cast<Request *>(context);
        if (why) return r->end({{}, words(why, r->name)});
        const Ref<CFDictionaryRef> d(DADiskCopyDescription(disk));
        const QString path = d ? mountPath(d.get()) : QString();
        r->end({path, path.isEmpty() ? u"That did not work with “%1”."_s.arg(r->name) : QString()});
    }
    static void unmounted(DADiskRef, DADissenterRef why, void *context)
    {
        auto *r = static_cast<Request *>(context);
        if (why) return r->end({{}, words(why, r->name)});
        DADiskEject(r->whole.get(), kDADiskEjectOptionDefault, &ejected, r);
    }
    /// It is safe to unplug by now; not every disk can do more.
    static void ejected(DADiskRef, DADissenterRef why, void *context)
    {
        auto *r = static_cast<Request *>(context);
        if (why) qWarning("[Files] eject: %s", qPrintable(words(why, r->name)));
        r->end({});
    }

    Ref<DASessionRef> m_session;
    dispatch_queue_t m_queue;
    QMap<QString, Disk> m_disks; ///< By device.
};

} // namespace

std::unique_ptr<DiskSource> DiskSource::ofSystem()
{
    if (const auto session = DASessionCreate(nullptr)) return std::make_unique<Arbitration>(session);
    qWarning("[Files] diskarbitrationd does not answer");
    return nullptr;
}

} // namespace nexit
