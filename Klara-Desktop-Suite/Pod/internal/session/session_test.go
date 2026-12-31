package session

import (
	"context"
	"fmt"
	"os"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/bus"
	"klara/pod/internal/pam"
	"klara/pod/internal/testbus"
)

// fakeRoot plays AccountsService, logind and polkitd.
type fakeRoot struct {
	conn  *dbus.Conn
	mu    sync.Mutex
	users map[dbus.ObjectPath]map[string]dbus.Variant
	calls []string
	agent string // unique name of the registered agent
}

func (f *fakeRoot) log(s string) { f.mu.Lock(); f.calls = append(f.calls, s); f.mu.Unlock() }
func (f *fakeRoot) has(s string) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, c := range f.calls {
		if strings.HasPrefix(c, s) {
			return true
		}
	}
	return false
}

func (f *fakeRoot) add(uid uint64, name, real string, kind int32) dbus.ObjectPath {
	p := dbus.ObjectPath("/org/freedesktop/Accounts/User" + strconv.Itoa(int(uid)))
	f.mu.Lock()
	f.users[p] = map[string]dbus.Variant{"Uid": dbus.MakeVariant(uid), "UserName": dbus.MakeVariant(name),
		"RealName": dbus.MakeVariant(real), "AccountType": dbus.MakeVariant(kind), "SystemAccount": dbus.MakeVariant(false),
		"IconFile": dbus.MakeVariant(""), "AutomaticLogin": dbus.MakeVariant(false)}
	f.mu.Unlock()
	u := &fakeUser{f, p}
	f.conn.Export(u, p, userIface)
	f.conn.Export(u, p, "org.freedesktop.DBus.Properties")
	return p
}

type fakeUser struct {
	f *fakeRoot
	p dbus.ObjectPath
}

func (u *fakeUser) set(k string, v any) *dbus.Error {
	u.f.mu.Lock()
	u.f.users[u.p][k] = dbus.MakeVariant(v)
	u.f.mu.Unlock()
	return nil
}
func (u *fakeUser) GetAll(string) (map[string]dbus.Variant, *dbus.Error) {
	u.f.mu.Lock()
	defer u.f.mu.Unlock()
	out := map[string]dbus.Variant{}
	for k, v := range u.f.users[u.p] {
		out[k] = v
	}
	return out, nil
}
func (u *fakeUser) SetRealName(s string) *dbus.Error     { return u.set("RealName", s) }
func (u *fakeUser) SetIconFile(s string) *dbus.Error     { return u.set("IconFile", s) }
func (u *fakeUser) SetAccountType(k int32) *dbus.Error   { return u.set("AccountType", k) }
func (u *fakeUser) SetAutomaticLogin(b bool) *dbus.Error { return u.set("AutomaticLogin", b) }
func (u *fakeUser) SetPassword(hash, hint string) *dbus.Error {
	u.f.log("password " + string(u.p) + " " + hash)
	return nil
}

type fakeAccounts struct{ f *fakeRoot }

func (a fakeAccounts) Get(_, name string) (dbus.Variant, *dbus.Error) {
	return dbus.MakeVariant("23"), nil
}
func (a fakeAccounts) ListCachedUsers() ([]dbus.ObjectPath, *dbus.Error) {
	a.f.mu.Lock()
	defer a.f.mu.Unlock()
	out := []dbus.ObjectPath{}
	for p := range a.f.users {
		out = append(out, p)
	}
	return out, nil
}
func (a fakeAccounts) find(k string, want any) (dbus.ObjectPath, *dbus.Error) {
	a.f.mu.Lock()
	defer a.f.mu.Unlock()
	for p, u := range a.f.users {
		if u[k].Value() == want {
			return p, nil
		}
	}
	return "/", dbus.NewError(accountsName+".Error.Failed", []any{"no user"})
}
func (a fakeAccounts) FindUserById(id int64) (dbus.ObjectPath, *dbus.Error) {
	return a.find("Uid", uint64(id))
}
func (a fakeAccounts) FindUserByName(n string) (dbus.ObjectPath, *dbus.Error) {
	return a.find("UserName", n)
}
func (a fakeAccounts) CreateUser(name, real string, kind int32) (dbus.ObjectPath, *dbus.Error) {
	if name == "refused" {
		return "/", dbus.NewError(accountsName+".Error.PermissionDenied", []any{"no"})
	}
	return a.f.add(59001, name, real, kind), nil
}
func (a fakeAccounts) DeleteUser(id int64, files bool) *dbus.Error {
	a.f.log("delete " + strconv.Itoa(int(id)) + " " + strconv.FormatBool(files))
	return nil
}

type fakeLogin struct{ f *fakeRoot }

const fakeSession = dbus.ObjectPath("/org/freedesktop/login1/session/_31")

func (l fakeLogin) GetSession(string) (dbus.ObjectPath, *dbus.Error) { return fakeSession, nil }
func (l fakeLogin) CanPowerOff() (string, *dbus.Error)               { return "yes", nil }
func (l fakeLogin) CanReboot() (string, *dbus.Error)                 { return "challenge", nil }
func (l fakeLogin) CanSuspend() (string, *dbus.Error)                { return "na", nil }
func (l fakeLogin) Reboot(bool) *dbus.Error                          { l.f.log("reboot"); return nil }
func (l fakeLogin) SetLockedHint(on bool) *dbus.Error {
	l.f.log("hint " + strconv.FormatBool(on))
	return nil
}

type fakePolkit struct{ f *fakeRoot }

func (p fakePolkit) RegisterAuthenticationAgent(sender dbus.Sender, _ subject, _, path string) *dbus.Error {
	p.f.mu.Lock()
	p.f.agent = string(sender)
	p.f.mu.Unlock()
	return nil
}

type env struct {
	root *fakeRoot
	svc  *Service
	c    *dbus.Conn
	seen <-chan *dbus.Signal
	ctx  context.Context
	me   *user.User
}

func setup(t *testing.T) *env {
	t.Setenv("XDG_SESSION_ID", "1")
	addr := testbus.Start(t)
	f := &fakeRoot{conn: testbus.Connect(t, addr), users: map[dbus.ObjectPath]map[string]dbus.Variant{}}
	f.conn.Export(fakeAccounts{f}, "/org/freedesktop/Accounts", accountsIface)
	f.conn.Export(fakeAccounts{f}, "/org/freedesktop/Accounts", "org.freedesktop.DBus.Properties")
	f.conn.Export(fakeLogin{f}, loginPath, loginIface)
	f.conn.Export(fakeLogin{f}, fakeSession, loginName+".Session")
	f.conn.Export(fakePolkit{f}, polkitPath, polkitIface)
	for _, n := range []string{accountsName, loginName, polkitName} {
		if _, err := f.conn.RequestName(n, 0); err != nil {
			t.Fatal(err)
		}
	}
	me, err := user.Current()
	if err != nil {
		t.Fatal(err)
	}
	me = &user.User{Uid: me.Uid, Username: me.Username, HomeDir: t.TempDir()}
	uid, _ := strconv.Atoi(me.Uid)
	f.add(uint64(uid), me.Username, "Me Myself", 1)
	f.add(59000, "ana", "Ana", 0)

	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	t.Cleanup(cancel)
	session := testbus.Start(t)
	c := testbus.Connect(t, session)
	seen := testbus.Signals(t, c, Name)
	svc := newService(me, testbus.Connect(t, addr), func(u, p string) error {
		if u == me.Username && p == "right" {
			return nil
		}
		return pam.ErrWrongPassword
	})
	svc.accounts.passwd = "/dev/null"
	go svc.Run(ctx, testbus.Connect(t, session))
	e := &env{f, svc, c, seen, ctx, me}
	for ctx.Err() == nil { // until logind was found and the agent registered
		f.mu.Lock()
		ready := f.agent != ""
		f.mu.Unlock()
		if ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	time.Sleep(50 * time.Millisecond) // and logind is watched
	return e
}

func (e *env) wait(t *testing.T, signal string) []any {
	t.Helper()
	for {
		select {
		case m := <-e.seen:
			if m.Name == Name+"."+signal {
				return m.Body
			}
		case <-e.ctx.Done():
			t.Fatalf("no %s", signal)
		}
	}
}

type secret string

// ask passes secrets through pipes, and returns the error code.
func (e *env) ask(method string, args []any, out ...any) string {
	for i, a := range args {
		if s, is := a.(secret); is {
			fd, f, err := bus.Secret(string(s))
			if err != nil {
				return err.Error()
			}
			defer f.Close()
			args[i] = fd
		}
	}
	if err := bus.Call(e.ctx, e.c, Name, Path, method, args, out...); err != nil {
		return bus.AsError(err).Code
	}
	return ""
}

func (e *env) people(t *testing.T) (l []Account) {
	t.Helper()
	var raw []dict
	var edit bool
	if c := e.ask("ListAccounts", nil, &raw, &edit); c != "" || !edit {
		t.Fatal(c, edit)
	}
	if err := bus.Decode(raw, &l); err != nil {
		t.Fatal(err)
	}
	return l
}

func TestLockAndPower(t *testing.T) {
	e := setup(t)
	var info struct {
		Account Account         `json:"account"`
		Can     map[string]bool `json:"can"`
	}
	var raw dict
	c := e.ask("Info", nil, &raw)
	if err := bus.Decode(raw, &info); err != nil || c != "" || info.Account.RealName != "Me Myself" || !info.Account.Admin {
		t.Fatalf("%s %+v", c, info)
	}
	if !info.Can["shutdown"] || !info.Can["restart"] || info.Can["sleep"] {
		t.Errorf("can: %v", info.Can)
	}
	e.ask("Lock", nil)
	if c := e.ask("Unlock", []any{secret("wrong")}); c != "wrong_password" {
		t.Errorf("wrong password: %q", c)
	}
	if c := e.ask("Unlock", []any{secret("right")}); c != "" {
		t.Errorf("right password: %q", c)
	}
	if c := e.ask("Power", []any{"restart"}); c != "" || !e.root.has("reboot") {
		t.Errorf("restart: %q", c)
	}
	if c := e.ask("Power", []any{"format"}); c != "bad_request" {
		t.Errorf("nonsense: %q", c)
	}
	e.root.conn.Emit(fakeSession, loginName+".Session.Lock")
	e.wait(t, "LockRequested")
	e.root.conn.Emit(loginPath, loginIface+".PrepareForSleep", true)
	e.wait(t, "LockRequested")
	if !e.root.has("hint true") || !e.root.has("hint false") {
		t.Error("logind was not told")
	}
}

func TestGuessingIsSlowedDown(t *testing.T) {
	now := time.Unix(0, 0)
	g := &guard{now: func() time.Time { return now }, check: func(_, p string) error {
		if p == "right" {
			return nil
		}
		return pam.ErrWrongPassword
	}}
	for i := 0; i < 5; i++ {
		g.Check("u", "x")
	}
	if c := bus.AsError(g.Check("u", "right")).Code; c != "throttled" {
		t.Errorf("sixth try: %s", c)
	}
	now = now.Add(31 * time.Second)
	if err := g.Check("u", "right"); err != nil {
		t.Error(err)
	}
}

func TestAccounts(t *testing.T) {
	e := setup(t)
	if c := e.ask("UpdateAccount", []any{"ana", dict{"real_name": dbus.MakeVariant("Ana Maria")}}); c != "" {
		t.Fatal(c)
	}
	e.wait(t, "AccountsChanged")
	l := e.people(t)
	if len(l) != 2 || !l[0].Me || l[1].RealName != "Ana Maria" {
		t.Fatalf("%+v", l)
	}
	if c := e.ask("CreateAccount", []any{secret("s3cret"), "boris", "Boris", false}); c != "" {
		t.Fatal(c)
	}
	if !e.root.has("password /org/freedesktop/Accounts/User59001 $") {
		t.Error("the new password must arrive hashed")
	}
	for _, x := range []struct {
		method string
		args   []any
		want   string
	}{
		{"CreateAccount", []any{secret("abcd"), "../x", "X", false}, "bad_name"},
		{"CreateAccount", []any{secret("abcd"), "x", "a:b", false}, "bad_name"},
		{"CreateAccount", []any{secret("a"), "x", "X", false}, "bad_password"},
		{"CreateAccount", []any{secret("abcd"), "root", "X", false}, "exists"},
		{"CreateAccount", []any{secret("abcd"), "refused", "X", false}, "denied"},
		{"DeleteAccount", []any{e.me.Username, false}, "own_account"},
		{"DeleteAccount", []any{"nobody-here", false}, "not_found"},
		{"UpdateAccount", []any{e.me.Username, dict{"admin": dbus.MakeVariant(false)}}, "last_admin"},
		{"SetPassword", []any{secret("wrong"), secret("abcd"), e.me.Username}, "wrong_password"},
		{"SetPassword", []any{secret("right"), secret("abcd"), e.me.Username}, ""},
		{"DeleteAccount", []any{"ana", true}, ""},
	} {
		if c := e.ask(x.method, x.args); c != x.want {
			t.Errorf("%s %v: %q, want %q", x.method, x.args, c, x.want)
		}
	}
	if !e.root.has("delete 59000 true") {
		t.Error("ana was not deleted")
	}
}

func TestOwnPictureWithoutTheService(t *testing.T) {
	me, _ := user.Current()
	uid, _ := strconv.Atoi(me.Uid)
	home := t.TempDir()
	a := &accounts{me: uid, home: home, passwd: "/etc/passwd"}
	pic := filepath.Join(home, "p.png")
	os.WriteFile(pic, []byte("png"), 0o600)
	if err := a.update(context.Background(), AccountChange{UserName: me.Username, Icon: &pic}); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(home + "/.face"); string(b) != "png" {
		t.Error("no picture")
	}
	if err := a.update(context.Background(), AccountChange{UserName: "someone", Icon: &pic}); bus.AsError(err).Code != "service_missing" {
		t.Error(err)
	}
}

func TestPolkitAgent(t *testing.T) {
	e := setup(t)
	e.svc.agent.verify = func(_ context.Context, u, cookie, p string) error {
		if u == e.me.Username && cookie == "c1" && p == "right" {
			return nil
		}
		return pam.ErrWrongPassword
	}
	uid, _ := strconv.Atoi(e.me.Uid)
	ids := []identity{{"unix-user", map[string]dbus.Variant{"uid": dbus.MakeVariant(uint32(0))}},
		{"unix-user", map[string]dbus.Variant{"uid": dbus.MakeVariant(uint32(uid))}}}
	begin := func(from *dbus.Conn) chan error {
		done := make(chan error, 1)
		e.root.mu.Lock()
		name := e.root.agent
		e.root.mu.Unlock()
		go func() {
			done <- from.Object(name, agentPath).Call(polkitName+".AuthenticationAgent.BeginAuthentication", 0,
				"org.x.y", "Do it", "", map[string]string{}, "c1", ids).Err
		}()
		return done
	}
	if err := <-begin(e.svc.conn); err == nil {
		t.Error("only polkitd may ask for a password")
	}
	done := begin(e.root.conn)
	var asked AuthRequest
	if b := e.wait(t, "AuthRequested"); bus.Decode(b[0], &asked) != nil || asked.User != e.me.Username || strings.Contains(fmt.Sprint(b), "c1") {
		t.Errorf("%v", b)
	}
	if c := e.ask("Authenticate", []any{secret("no"), "1"}); c != "wrong_password" {
		t.Errorf("wrong: %q", c)
	}
	if c := e.ask("Authenticate", []any{secret("right"), "1"}); c != "" {
		t.Errorf("right: %q", c)
	}
	if err := <-done; err != nil {
		t.Error(err)
	}
	done = begin(e.root.conn)
	e.wait(t, "AuthRequested")
	e.ask("CancelAuthentication", []any{"2"})
	if err := <-done; err == nil {
		t.Error("cancelling must refuse")
	}
}

func TestHelperDialog(t *testing.T) {
	for name, x := range map[string]struct {
		out  string
		want error
	}{
		"ok":      {"PAM_PROMPT_ECHO_OFF Password: \nSUCCESS\n", nil},
		"wrong":   {"PAM_PROMPT_ECHO_OFF Password: \nFAILURE\n", pam.ErrWrongPassword},
		"silence": {"", pam.ErrUnavailable},
	} {
		var in strings.Builder
		if err := helperDialog(&in, strings.NewReader(x.out), "cookie", "pw"); err != x.want {
			t.Errorf("%s: %v", name, err)
		}
		if x.out != "" && in.String() != "cookie\npw\n" {
			t.Errorf("%s: sent %q", name, in.String())
		}
	}
}
