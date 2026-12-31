package pam

import (
	"os"
	"path/filepath"
	"testing"
)

// A PAM service of our own: the password is compared by a script, so no real
// account is involved.
func TestCheck(t *testing.T) {
	dir := t.TempDir()
	script := filepath.Join(dir, "check")
	os.WriteFile(script, []byte("#!/bin/sh\nread -r p\n[ \"$p\" = 'pa ss' ]\n"), 0o755)
	os.WriteFile(filepath.Join(dir, "t"), []byte("auth required pam_exec.so quiet expose_authtok "+script+"\n"), 0o644)
	os.WriteFile(filepath.Join(dir, "closed"), []byte("auth required pam_deny.so\n"), 0o644)
	c := Checker{Service: "t", ConfDir: dir}
	if err := c.Check("nobody", "pa ss"); err != nil {
		t.Errorf("right password: %v", err)
	}
	for _, p := range []string{"", "pass", "pa ss\x00"} {
		if c.Check("nobody", p) == nil {
			t.Errorf("%q accepted", p)
		}
	}
	if (Checker{Service: "closed", ConfDir: dir}).Check("nobody", "pa ss") == nil {
		t.Error("pam_deny accepted")
	}
	if (Checker{Service: "missing", ConfDir: dir}).Check("nobody", "pa ss") == nil {
		t.Error("a missing service accepted")
	}
}
