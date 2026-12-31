// Package bus puts Klara's services on the session D-Bus: errors with codes,
// who may call, secrets, and values for a{sv}. The interfaces are described
// in docs/DBUS.md.
package bus

import (
	"encoding/json"
	"errors"
	"fmt"
	"strings"

	"github.com/godbus/dbus/v5"
)

// ErrorPrefix comes before the code in the name of a D-Bus error.
const ErrorPrefix = "org.klara.Error."

var ErrClosed = errors.New("the session bus went away")

// Error is a failure with a stable machine-readable code.
type Error struct {
	Code    string          `json:"code"`
	Message string          `json:"message"`
	Detail  json.RawMessage `json:"detail,omitempty"`
}

func (e *Error) Error() string { return e.Code + ": " + e.Message }

// Errorf makes an error with a code.
func Errorf(code, format string, args ...any) *Error {
	return &Error{Code: code, Message: fmt.Sprintf(format, args...)}
}

// AsError converts any error to one with a code ("internal" if it has none).
func AsError(err error) *Error {
	var e *Error
	if errors.As(err, &e) {
		return e
	}
	var d dbus.Error
	var p *dbus.Error
	if errors.As(err, &p) && p != nil {
		d = *p
	} else if !errors.As(err, &d) {
		return &Error{Code: "internal", Message: err.Error()}
	}
	code, ours := strings.CutPrefix(d.Name, ErrorPrefix)
	if !ours {
		return &Error{Code: "internal", Message: d.Error()}
	}
	e = &Error{Code: code}
	if len(d.Body) > 0 {
		e.Message, _ = d.Body[0].(string)
	}
	if len(d.Body) > 1 {
		e.Detail, _ = json.Marshal(plain(d.Body[1]))
	}
	return e
}

// toDBus is how a caller sees err: message and details in the body.
func toDBus(err error) *dbus.Error {
	e := AsError(err)
	detail := map[string]dbus.Variant{}
	var m map[string]any
	if json.Unmarshal(e.Detail, &m) == nil && m != nil {
		detail = Dict(m)
	}
	return dbus.NewError(ErrorPrefix+e.Code, []any{e.Message, detail})
}

// ParseScope extracts package and instance id from a cgroup path containing
// app-<package_id>-<instance_id>.scope (instance ids have no dash).
func ParseScope(cgroup string) (pkg, instance string, ok bool) {
	for _, part := range strings.Split(strings.TrimSpace(cgroup), "/") {
		s, found := strings.CutSuffix(part, ".scope")
		if !found {
			continue
		}
		if s, found = strings.CutPrefix(s, "app-klara.pod-"); !found {
			continue
		}
		if i := strings.LastIndexByte(s, '-'); i > 0 && i < len(s)-1 {
			return s[:i], s[i+1:], true
		}
	}
	return "", "", false
}
