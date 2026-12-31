package bus

import (
	"bytes"
	"encoding/json"
	"io"
	"os"
	"reflect"
	"time"

	"github.com/godbus/dbus/v5"
	"golang.org/x/sys/unix"
)

type dict = map[string]dbus.Variant

// Dict makes an a{sv} of a struct or map, named by its JSON tags. Whole
// numbers become x, objects a{sv}; null is left out.
func Dict(v any) dict {
	b, err := json.Marshal(v)
	if err != nil {
		return dict{}
	}
	d := json.NewDecoder(bytes.NewReader(b))
	d.UseNumber()
	var m map[string]any
	if d.Decode(&m) != nil {
		return dict{}
	}
	return toDict(m)
}

func toDict(m map[string]any) dict {
	out := dict{}
	for k, v := range m {
		if x := toValue(v); x != nil {
			out[k] = dbus.MakeVariant(x)
		}
	}
	return out
}

func toValue(v any) any {
	switch v := v.(type) {
	case json.Number:
		if i, err := v.Int64(); err == nil {
			return i
		}
		f, _ := v.Float64()
		return f
	case map[string]any:
		return toDict(v)
	case []any:
		if len(v) > 0 {
			if _, ok := v[0].(map[string]any); ok {
				out := []dict{}
				for _, x := range v {
					m, _ := x.(map[string]any)
					out = append(out, toDict(m))
				}
				return out
			}
			if _, ok := v[0].(json.Number); ok {
				out := []int64{}
				for _, x := range v {
					n, _ := x.(json.Number)
					i, _ := n.Int64()
					out = append(out, i)
				}
				return out
			}
		}
		out := []string{}
		for _, x := range v {
			s, _ := x.(string)
			out = append(out, s)
		}
		return out
	}
	return v // string, bool, nil
}

// Decode reads what Dict made into a struct with JSON tags.
func Decode(from, into any) error {
	b, err := json.Marshal(plain(from))
	if err == nil {
		err = json.Unmarshal(b, into)
	}
	if err != nil {
		return Errorf("bad_request", "%v", err)
	}
	return nil
}

func plain(v any) any {
	if x, ok := v.(dbus.Variant); ok {
		return plain(x.Value())
	}
	r := reflect.ValueOf(v)
	switch r.Kind() {
	case reflect.Map:
		if r.Type().Key().Kind() != reflect.String {
			return nil
		}
		out := map[string]any{}
		for i := r.MapRange(); i.Next(); {
			out[i.Key().String()] = plain(i.Value().Interface())
		}
		return out
	case reflect.Slice:
		out := make([]any, r.Len())
		for i := range out {
			out[i] = plain(r.Index(i).Interface())
		}
		return out
	}
	return v
}

// maxSecret bounds a password.
const maxSecret = 4096

// ReadSecret reads a password from the pipe a caller passed. Anybody may
// listen to the messages of the session bus, but not to that pipe.
func ReadSecret(fd dbus.UnixFD) (string, error) {
	bad := Errorf("bad_request", "a password comes through a pipe") // never echo it
	var st unix.Stat_t
	err := unix.Fstat(int(fd), &st)
	if err == nil {
		err = unix.SetNonblock(int(fd), true) // for the deadline
	}
	f := os.NewFile(uintptr(fd), "secret")
	if f == nil {
		return "", bad
	}
	defer f.Close()
	if err != nil || st.Mode&unix.S_IFMT != unix.S_IFIFO {
		return "", bad
	}
	f.SetReadDeadline(time.Now().Add(5 * time.Second))
	b, err := io.ReadAll(io.LimitReader(f, maxSecret+1))
	if err != nil || len(b) > maxSecret {
		return "", bad
	}
	return string(b), nil
}

// Secret is the caller's side: close the file after the call.
func Secret(s string) (dbus.UnixFD, *os.File, error) {
	if len(s) > maxSecret {
		return 0, nil, Errorf("bad_request", "the password is too long")
	}
	r, w, err := os.Pipe()
	if err != nil {
		return 0, nil, err
	}
	w.WriteString(s)
	w.Close()
	return dbus.UnixFD(r.Fd()), r, nil
}
