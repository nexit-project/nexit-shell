package pam

import (
	"os"
	"os/user"
	"path/filepath"
	"testing"
)

func TestCheck(t *testing.T) {
	me, err := user.Current()
	if err != nil {
		t.Fatal(err)
	}
	h := filepath.Join(t.TempDir(), "helper")
	os.WriteFile(h, []byte("#!/bin/sh\np=$(cat)\n[ \"$p\" != broken ] || exit 2\n[ \"$p\" = 'pa ss' ]\n"), 0o755)
	c := Checker{Helper: h}
	for p, want := range map[string]error{"pa ss": nil, "pass": ErrWrongPassword, "": ErrWrongPassword, "pa ss\x00": ErrWrongPassword, "broken": ErrUnavailable} {
		if err := c.Check(me.Username, p); err != want {
			t.Errorf("%q: %v", p, err)
		}
	}
	if err := c.Check("someone-else", "pa ss"); err != ErrUnavailable {
		t.Errorf("another person: %v", err)
	}
	if err := (Checker{Helper: h + "x"}).Check(me.Username, "pa ss"); err != ErrUnavailable {
		t.Errorf("no helper: %v", err)
	}
}
