// Package session is sessiond: locking, power and accounts for the person
// logged in to Klara. It runs as that person; root's work is done by logind,
// AccountsService and polkit.
package session

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"os"
	"os/user"
	"strconv"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/bus"
	"klara/pod/internal/pam"
)

const (
	Name = "org.klara.Session1"
	Path = "/org/klara/Session1"

	loginName  = "org.freedesktop.login1"
	loginPath  = "/org/freedesktop/login1"
	loginIface = loginName + ".Manager"
)

type Service struct {
	me       *user.User
	conn     *dbus.Conn // nil without a system bus
	accounts *accounts
	agent    *agent
	guard    *guard
	session  dbus.ObjectPath // logind session, "" if none
	id       string

	mu      sync.Mutex
	svc     *bus.Service
	locked  bool
	inhibit *os.File // delays sleep until the screen is locked
}

func New() (*Service, error) {
	me, err := user.Current()
	if err != nil {
		return nil, err
	}
	conn, err := dbus.ConnectSystemBus()
	if err != nil {
		log.Printf("no system bus: %v", err)
		conn = nil
	}
	return newService(me, conn, pam.System().Check), nil
}

func newService(me *user.User, conn *dbus.Conn, check func(user, password string) error) *Service {
	uid, _ := strconv.Atoi(me.Uid)
	g := &guard{check: check, now: time.Now}
	s := &Service{me: me, conn: conn, guard: g}
	s.accounts = &accounts{conn: conn, passwd: "/etc/passwd", me: uid, home: me.HomeDir, check: g.Check}
	if conn != nil {
		s.agent = newAgent(conn, uid, s.emit)
	}
	return s
}

// guard slows guessing down: after five wrong passwords in a row every
// further try costs half a minute.
type guard struct {
	mu    sync.Mutex
	wrong int
	until time.Time
	check func(user, password string) error
	now   func() time.Time
}

func (g *guard) Check(user, password string) error {
	g.mu.Lock() // one at a time
	defer g.mu.Unlock()
	if left := g.until.Sub(g.now()); left > 0 {
		secs := int(left.Seconds()) + 1
		detail, _ := json.Marshal(map[string]int{"retry_after": secs})
		return &bus.Error{Code: "throttled", Message: fmt.Sprintf("Too many attempts. Try again in %d seconds.", secs), Detail: detail}
	}
	err := g.check(user, password)
	if err == nil {
		g.wrong = 0
	} else if err == pam.ErrWrongPassword {
		if g.wrong++; g.wrong >= 5 {
			g.until = g.now().Add(30 * time.Second)
		}
	}
	return passwordError(err)
}

// Run serves on the session bus until ctx ends.
func (s *Service) Run(ctx context.Context, session *dbus.Conn) error {
	svc, err := bus.NewService(ctx, session, Name, Path, s.methods(), map[string][]string{
		"LockRequested": nil, "Unlocked": nil, "Woke": nil,
		"AuthRequested": {"a{sv}"}, "AuthFinished": {"s"}, "AccountsChanged": nil,
	})
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.svc = svc
	s.mu.Unlock()
	if s.conn != nil {
		defer s.conn.Close()
		s.findSession()
	}
	// Only the process that has the name is the session's polkit agent.
	return svc.Run(ctx, func() {
		if s.session == "" {
			return
		}
		if err := s.agent.register(s.id); err != nil {
			log.Printf("polkit agent: %v", err)
		} else {
			log.Print("polkit agent registered")
		}
		go s.watchLogin(ctx)
	})
}

func (s *Service) emit(signal string, args ...any) {
	s.mu.Lock()
	svc := s.svc
	s.mu.Unlock()
	if svc != nil {
		svc.Emit(signal, args...)
	}
}

// ── logind ────────────────────────────────────────────────────────────────

func (s *Service) login() dbus.BusObject { return s.conn.Object(loginName, loginPath) }

// findSession finds our logind session: the one we run in, or (under the
// user manager, which is in none) the person's graphical one.
func (s *Service) findSession() {
	type ref struct {
		ID   string
		Path dbus.ObjectPath
	}
	if id := os.Getenv("XDG_SESSION_ID"); id != "" && s.login().Call(loginIface+".GetSession", 0, id).Store(&s.session) == nil {
		s.id = id
		return
	}
	uid, _ := strconv.Atoi(s.me.Uid)
	var p dbus.ObjectPath
	if s.login().Call(loginIface+".GetUser", 0, uint32(uid)).Store(&p) != nil {
		return
	}
	v, err := s.conn.Object(loginName, p).GetProperty(loginName + ".User.Display")
	var r ref
	if err == nil && v.Store(&r) == nil && r.ID != "" {
		s.session, s.id = r.Path, r.ID
	}
}

func (s *Service) holdSleep() {
	var fd dbus.UnixFD
	if err := s.login().Call(loginIface+".Inhibit", 0, "sleep", "Klara", "Locks the screen first", "delay").Store(&fd); err != nil {
		return
	}
	s.mu.Lock()
	s.inhibit = os.NewFile(uintptr(fd), "inhibit")
	s.mu.Unlock()
}

func (s *Service) releaseSleep() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.inhibit != nil {
		s.inhibit.Close()
		s.inhibit = nil
	}
}

// watchLogin locks when logind says so (loginctl lock-session, lid) and
// before the machine sleeps.
func (s *Service) watchLogin(ctx context.Context) {
	ch := make(chan *dbus.Signal, 16)
	s.conn.Signal(ch)
	s.conn.AddMatchSignal(dbus.WithMatchSender(loginName), dbus.WithMatchInterface(loginIface), dbus.WithMatchMember("PrepareForSleep"))
	s.conn.AddMatchSignal(dbus.WithMatchSender(loginName), dbus.WithMatchObjectPath(s.session))
	s.holdSleep()
	for {
		select {
		case <-ctx.Done():
			return
		case sig, ok := <-ch:
			if !ok {
				return
			}
			switch sig.Name {
			case loginName + ".Session.Lock":
				s.emit("LockRequested")
			case loginName + ".Session.Unlock":
				// Only root or the person (from another login) can ask for it.
				s.setLocked(false)
				s.emit("Unlocked")
			case loginIface + ".PrepareForSleep":
				if len(sig.Body) == 1 && sig.Body[0] == true {
					s.emit("LockRequested")
					// The shell answers with Lock, which lets go.
					time.AfterFunc(3*time.Second, s.releaseSleep)
				} else {
					s.releaseSleep()
					s.holdSleep()
					s.emit("Woke")
				}
			}
		}
	}
}

func (s *Service) setLocked(on bool) {
	s.mu.Lock()
	s.locked = on
	s.mu.Unlock()
	if s.conn != nil && s.session != "" {
		s.conn.Object(loginName, s.session).Call(loginName+".Session.SetLockedHint", dbus.FlagNoReplyExpected, on)
	}
}

var powerMethods = map[string]string{"shutdown": "PowerOff", "restart": "Reboot", "sleep": "Suspend"}

// can reports which power actions exist here; "challenge" means after a
// password, which our agent asks for.
func (s *Service) can() map[string]bool {
	out := map[string]bool{"shutdown": false, "restart": false, "sleep": false}
	if s.conn == nil {
		return out
	}
	for k, m := range powerMethods {
		var r string
		if s.login().Call(loginIface+".Can"+m, 0).Store(&r) == nil {
			out[k] = r == "yes" || r == "challenge"
		}
	}
	return out
}

// ── methods ───────────────────────────────────────────────────────────────

type dict = map[string]dbus.Variant

// Passwords are the first arguments: package:dbus of the shell forgets to
// align a file descriptor that follows a string.
func (s *Service) methods() map[string]bus.Method {
	return map[string]bus.Method{
		"Info": {Run: s.info},
		"Lock": {Run: func(context.Context) error { // the shell has covered the screen
			s.setLocked(true)
			s.releaseSleep()
			return nil
		}},
		"Unlock": {Run: func(_ context.Context, password dbus.UnixFD) error {
			p, err := bus.ReadSecret(password)
			if err != nil {
				return err
			}
			if err := s.guard.Check(s.me.Username, p); err != nil {
				return err
			}
			s.setLocked(false)
			return nil
		}},
		"Power": {Run: s.power},
		"Authenticate": {Run: func(ctx context.Context, password dbus.UnixFD, id string) error {
			p, err := bus.ReadSecret(password)
			if err != nil {
				return err
			}
			return s.answer(ctx, id, p, false)
		}},
		"CancelAuthentication": {Run: func(ctx context.Context, id string) error { return s.answer(ctx, id, "", true) }},
		"ListAccounts": {Run: func(ctx context.Context) ([]dict, bool, error) {
			list, err := s.accounts.list(ctx)
			out := []dict{}
			for _, a := range list {
				out = append(out, bus.Dict(a))
			}
			return out, s.accounts.service(), err
		}},
		"UpdateAccount": {Run: func(ctx context.Context, user string, changes dict) error {
			var c AccountChange
			if err := bus.Decode(changes, &c); err != nil {
				return err
			}
			c.UserName = user
			return s.changed(s.accounts.update(ctx, c))
		}},
		"SetPassword": {Run: func(ctx context.Context, old, password dbus.UnixFD, user string) error {
			o, err := bus.ReadSecret(old)
			p, err2 := bus.ReadSecret(password)
			if err := errors.Join(err, err2); err != nil {
				return err
			}
			return s.accounts.setPassword(ctx, user, o, p)
		}},
		"CreateAccount": {Run: func(ctx context.Context, password dbus.UnixFD, user, realName string, admin bool) error {
			p, err := bus.ReadSecret(password)
			if err != nil {
				return err
			}
			return s.changed(s.accounts.create(ctx, user, realName, p, admin))
		}},
		"DeleteAccount": {Run: func(ctx context.Context, user string, files bool) error {
			return s.changed(s.accounts.remove(ctx, user, files))
		}},
	}
}

func (s *Service) info(ctx context.Context) (dict, error) {
	list, err := s.accounts.list(ctx)
	if err != nil {
		return nil, err
	}
	var me *Account
	for i := range list {
		if list[i].Me {
			me = &list[i]
		}
	}
	asks := []AuthRequest{}
	if s.agent != nil {
		asks = s.agent.waiting()
	}
	return bus.Dict(map[string]any{"account": me, "can": s.can(), "auth": asks}), nil
}

func (s *Service) power(ctx context.Context, action string) error {
	method, ok := powerMethods[action]
	if !ok {
		return bus.Errorf("bad_request", "unknown action")
	}
	if s.conn == nil {
		return bus.Errorf("service_missing", "This system cannot do that.")
	}
	return call(ctx, s.login(), loginIface+"."+method, nil, true)
}

func (s *Service) answer(ctx context.Context, id, password string, cancel bool) error {
	if s.agent == nil {
		return bus.Errorf("not_found", "nothing to answer")
	}
	return s.agent.respond(ctx, id, password, cancel)
}

// changed tells every view to read the accounts again, also after an error:
// part of the change may have happened.
func (s *Service) changed(err error) error {
	s.emit("AccountsChanged")
	return err
}
