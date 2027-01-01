// skal: opens a window of Skal and runs a program in it.
//
//   skal [-e] [command [args…]]   no command: the shell of the user
//
// It ends with the program, and with its status, so others can wait for it.
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <string_view>

extern char **environ;

namespace {

std::string variable(const char *name)
{
    const char *v = std::getenv(name);
    return v ? v : "";
}

int connectToSkal()
{
    const std::string chosen = variable("SKAL_SOCK");
    const std::string path = chosen.empty() ? variable("XDG_RUNTIME_DIR") + "/klara-skal-" + variable("WAYLAND_DISPLAY") + ".sock" : chosen;
    sockaddr_un a{};
    a.sun_family = AF_UNIX;
    if (path.size() >= sizeof(a.sun_path)) return -1;
    std::memcpy(a.sun_path, path.c_str(), path.size() + 1);
    const int fd = ::socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd >= 0 && ::connect(fd, reinterpret_cast<sockaddr *>(&a), sizeof(a)) == 0) return fd;
    if (fd >= 0) ::close(fd);
    return -1;
}

} // namespace

int main(int argc, char **argv)
{
    int first = 1;
    const std::string_view option = argc > 1 ? argv[1] : "";
    if (option == "-h" || option == "--help") {
        std::puts("usage: skal [-e] [command [args...]]   open a Skal window");
        return 0;
    }
    if (option == "-e" || option == "--") ++first;

    const int fd = connectToSkal();
    if (fd < 0) {
        std::fputs("skal: Skal is part of the Klara desktop, which is not running here\n", stderr);
        return 1;
    }
    // The folder, the number of words, the words, the environment: each ends
    // with a 0, and one more ends it all.
    char folder[4096];
    std::string request = ::getcwd(folder, sizeof(folder)) ? folder : "/";
    request += '\0';
    request += std::to_string(argc - first);
    request += '\0';
    for (int i = first; i < argc; ++i) request.append(argv[i]) += '\0';
    for (char **v = environ; *v; ++v)
        if (**v) request.append(*v) += '\0';
    request += '\0';
    for (std::size_t done = 0; done < request.size();) {
        const auto n = ::write(fd, request.data() + done, request.size() - done);
        if (n <= 0) return 1;
        done += std::size_t(n);
    }
    unsigned char status = 0;
    return ::read(fd, &status, 1) == 1 ? status : 0;
}
