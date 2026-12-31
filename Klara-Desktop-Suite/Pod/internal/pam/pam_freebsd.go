package pam

/*
#cgo LDFLAGS: -lcrypt
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

static void wipe(char *s) { explicit_bzero(s, strlen(s)); free(s); }

// SHA-512 with a random salt; crypt(3) of FreeBSD has no yescrypt.
static char *hash(const char *password) {
	static const char set[] = "./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
	char salt[3 + 16 + 1] = "$6$";
	for (int i = 3; i < 19; i++) salt[i] = set[arc4random_uniform(64)];
	struct crypt_data data;
	memset(&data, 0, sizeof(data));
	char *h = crypt_r(password, salt, &data);
	char *out = h && h[0] == '$' ? strdup(h) : NULL;
	explicit_bzero(&data, sizeof(data));
	return out;
}
*/
import "C"

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

// Checker asks klara-checkpass (session/checkpass.c). Only root can read the
// passwords, and pam_unix has no helper of its own here as it has on Linux.
type Checker struct {
	Helper string
}

func System() Checker {
	self, err := os.Executable()
	if err != nil {
		return Checker{}
	}
	return Checker{Helper: filepath.Join(filepath.Dir(self), "../libexec/klara-checkpass")}
}

// Ready says why passwords cannot be checked, or nil.
func Ready() error {
	h := System().Helper
	fi, err := os.Stat(h)
	if err != nil {
		return err
	}
	if st, ok := fi.Sys().(*syscall.Stat_t); !ok || st.Uid != 0 || fi.Mode()&os.ModeSetuid == 0 {
		return fmt.Errorf("%s is not setuid root", h)
	}
	return nil
}

// Check only works for the person who runs this.
func (c Checker) Check(name, password string) error {
	if strings.ContainsRune(password, 0) {
		return ErrWrongPassword
	}
	if me, err := user.Current(); err != nil || me.Username != name {
		return ErrUnavailable
	}
	cmd := exec.Command(c.Helper)
	cmd.Stdin = strings.NewReader(password)
	err := cmd.Run()
	var exit *exec.ExitError
	if err == nil {
		return nil
	}
	if errors.As(err, &exit) && exit.ExitCode() == 1 {
		return ErrWrongPassword
	}
	return ErrUnavailable
}

// Hash makes a hash for master.passwd.
func Hash(password string) (string, error) {
	if strings.ContainsRune(password, 0) {
		return "", errors.New("bad password")
	}
	p := C.CString(password)
	defer C.wipe(p)
	h := C.hash(p)
	if h == nil {
		return "", errors.New("cannot hash the password")
	}
	defer C.free(unsafe.Pointer(h))
	return C.GoString(h), nil
}
