package pam

import (
	"strings"
	"testing"
)

func TestHash(t *testing.T) {
	a, err := Hash("secret")
	b, _ := Hash("secret")
	if err != nil || !strings.HasPrefix(a, "$") || a == b || strings.Contains(a, "secret") {
		t.Errorf("%v %q %q", err, a, b)
	}
}
