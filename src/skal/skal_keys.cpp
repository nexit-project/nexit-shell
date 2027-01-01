#include "skal_keys.h"

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

/// By the scan code of Linux, which xkb moves up by 8.
constexpr char kUsKeys[] = "\0\0" "1234567890-=\0\0qwertyuiop[]\0\0asdfghjkl;'`\0\\zxcvbnm,./\0\0\0 ";

char usKey(const QKeyEvent &e)
{
    const auto code = e.nativeScanCode();
    return code >= 8 && code - 8 < sizeof(kUsKeys) - 1 ? kUsKeys[code - 8] : '\0';
}

QByteArray utf8(const QString &s) { return s.toUtf8(); }

} // namespace

char shortcutKey(const QKeyEvent &e)
{
    const int key = e.key();
    if (key >= Qt::Key_A && key <= Qt::Key_Z) return char(key - Qt::Key_A + 'a');
    if (key >= 0x20 && key < 0x7f) return char(key);
    return usKey(e);
}

bool isModifier(int key)
{
    switch (key) {
    case Qt::Key_Shift:
    case Qt::Key_Control:
    case Qt::Key_Alt:
    case Qt::Key_AltGr:
    case Qt::Key_Meta:
    case Qt::Key_Super_L:
    case Qt::Key_Super_R:
    case Qt::Key_CapsLock:
    case Qt::Key_NumLock:
    case Qt::Key_ScrollLock: return true;
    default: return false;
    }
}

QString skalShortcut(const QKeyEvent &e)
{
    const auto mods = e.modifiers();
    const bool super = mods & Qt::MetaModifier, ctrl = mods & Qt::ControlModifier, shift = mods & Qt::ShiftModifier;
    if (mods & Qt::AltModifier || (!super && !ctrl)) return {};
    const char k = shortcutKey(e);
    if (super && ctrl) return k == 'f' ? u"enter_fullscreen"_s : QString();
    if (super) {
        if (!shift && k >= '1' && k <= '9') return u"tab_"_s + QChar::fromLatin1(k);
        switch (k) {
        case 'n': return shift ? QString() : u"new_window"_s;
        case 't': return shift ? QString() : u"new_tab"_s;
        case 'd': return shift ? u"split_down"_s : u"split_right"_s;
        case 'w': return shift ? u"close_window"_s : u"close_pane"_s;
        case 'c': return shift ? QString() : u"copy"_s;
        case 'v': return shift ? QString() : u"paste"_s;
        case 'a': return shift ? QString() : u"select_all"_s;
        case 'f': return shift ? QString() : u"find"_s;
        case 'g': return shift ? u"find_previous"_s : u"find_next"_s;
        case 'k': return shift ? QString() : u"clear"_s;
        case '0': return shift ? QString() : u"font_default"_s;
        case '=':
        case '+': return u"font_bigger"_s;
        case '-':
        case '_': return u"font_smaller"_s;
        case ']':
        case '}': return shift ? u"next_tab"_s : u"next_pane"_s;
        case '[':
        case '{': return shift ? u"previous_tab"_s : u"previous_pane"_s;
        case ',': return shift ? QString() : u"settings"_s;
        case 'm': return shift ? QString() : u"minimize"_s;
        case 'h': return shift ? QString() : u"hide"_s;
        case 'q': return shift ? QString() : u"quit"_s;
        default: return {};
        }
    }
    if (e.key() == Qt::Key_Tab || e.key() == Qt::Key_Backtab) return shift || e.key() == Qt::Key_Backtab ? u"previous_tab"_s : u"next_tab"_s;
    if (!shift) {
        switch (k) {
        case '=':
        case '+': return u"font_bigger"_s;
        case '-': return u"font_smaller"_s; // Ctrl+_ still undoes in a shell
        case '0': return u"font_default"_s;
        case ',': return u"settings"_s;
        default: return {};
        }
    }
    switch (k) {
    case 'c': return u"copy"_s;
    case 'v': return u"paste"_s;
    case 't': return u"new_tab"_s;
    case 'n': return u"new_window"_s;
    case 'e': return u"split_right"_s;
    case 'o': return u"split_down"_s;
    case 'w': return u"close_pane"_s;
    case 'q': return u"close_window"_s;
    case 'a': return u"select_all"_s;
    case 'f': return u"find"_s;
    case 'g': return u"find_next"_s;
    case 'h': return u"find_previous"_s;
    case 'k': return u"clear"_s;
    case ']':
    case '}': return u"next_pane"_s;
    case '[':
    case '{': return u"previous_pane"_s;
    case '=':
    case '+': return u"font_bigger"_s;
    default: return {};
    }
}

QByteArray keyBytes(const QKeyEvent &e, const Screen &screen)
{
    const auto mods = e.modifiers();
    const bool ctrl = mods & Qt::ControlModifier, alt = mods & Qt::AltModifier, shift = mods & Qt::ShiftModifier;
    const QByteArray esc = alt ? "\x1b" : "";
    const int held = 1 + shift + 2 * alt + 4 * ctrl;

    const auto arrow = [&](char c) {
        if (held > 1) return "\x1b[1;" + QByteArray::number(held) + c;
        return QByteArray(screen.cursorKeysApp() ? "\x1bO" : "\x1b[") + c;
    };
    const auto tilde = [&](int n) { return "\x1b[" + QByteArray::number(n) + (held > 1 ? ';' + QByteArray::number(held) : QByteArray()) + '~'; };
    const auto function = [&](char c) { return held > 1 ? "\x1b[1;" + QByteArray::number(held) + c : QByteArray("\x1bO") + c; };

    switch (e.key()) {
    case Qt::Key_Escape: return esc + '\x1b';
    case Qt::Key_Tab: return shift ? "\x1b[Z"_ba : esc + '\t';
    case Qt::Key_Backtab: return "\x1b[Z"_ba;
    case Qt::Key_Return:
    case Qt::Key_Enter: return esc + '\r';
    case Qt::Key_Backspace: return esc + (ctrl ? '\x08' : '\x7f');
    case Qt::Key_Up: return arrow('A');
    case Qt::Key_Down: return arrow('B');
    case Qt::Key_Right: return arrow('C');
    case Qt::Key_Left: return arrow('D');
    case Qt::Key_Home: return arrow('H');
    case Qt::Key_End: return arrow('F');
    case Qt::Key_Clear: return arrow('E');
    case Qt::Key_Insert: return tilde(2);
    case Qt::Key_Delete: return tilde(3);
    case Qt::Key_PageUp: return tilde(5);
    case Qt::Key_PageDown: return tilde(6);
    case Qt::Key_F1: return function('P');
    case Qt::Key_F2: return function('Q');
    case Qt::Key_F3: return function('R');
    case Qt::Key_F4: return function('S');
    case Qt::Key_F5: return tilde(15);
    case Qt::Key_F6: return tilde(17);
    case Qt::Key_F7: return tilde(18);
    case Qt::Key_F8: return tilde(19);
    case Qt::Key_F9: return tilde(20);
    case Qt::Key_F10: return tilde(21);
    case Qt::Key_F11: return tilde(23);
    case Qt::Key_F12: return tilde(24);
    default: break;
    }
    if (isModifier(e.key())) return {};

    if (ctrl) {
        const char k = shortcutKey(e);
        int code = -1;
        if (k >= 'a' && k <= 'z') code = k & 0x1f;
        else switch (k) {
            case ' ':
            case '@':
            case '2': code = 0; break;
            case '[':
            case '{':
            case '3': code = 0x1b; break;
            case '\\':
            case '|':
            case '4': code = 0x1c; break;
            case ']':
            case '}':
            case '5': code = 0x1d; break;
            case '^':
            case '6': code = 0x1e; break;
            case '-':
            case '_':
            case '/':
            case '?':
            case '7': code = 0x1f; break;
            case '8': code = 0x7f; break;
            default: break;
            }
        // AltGr comes as Ctrl and Alt on some systems: then it is a character.
        if (code < 0) return e.text().isEmpty() || e.text().at(0) < u' ' ? QByteArray() : utf8(e.text());
        return esc + char(code);
    }
    if (alt) {
        const QString text = e.text();
        if (!text.isEmpty() && text.at(0) >= u' ' && text.at(0) < u'\x7f') return esc + utf8(text);
        const char k = shortcutKey(e);
        if (!k) return utf8(text);
        return esc + (shift && k >= 'a' && k <= 'z' ? char(k - 'a' + 'A') : k);
    }
    return utf8(e.text());
}

} // namespace nexit
