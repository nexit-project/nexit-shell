// klara-checkpass: is the password on stdin the one of the person who runs
// this? For the lock screen on FreeBSD, where only root can check a password.
// Installed setuid root, so it does nothing else: it takes no arguments and
// answers only for the real user. The same as unix_chkpwd of Linux-PAM.
//   exit status   0 right   1 wrong   2 cannot tell
#include <sys/types.h>
#include <security/pam_appl.h>
#include <errno.h>
#include <pwd.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <syslog.h>
#include <unistd.h>

enum { RIGHT, WRONG, CANNOT_TELL };

static char password[4096 + 1];

// Answers hidden prompts with the password. A visible one (a one-time code)
// cannot be answered here.
static int converse(int n, const struct pam_message **msg, struct pam_response **out, void *data) {
	(void)data;
	if (n <= 0 || n > PAM_MAX_NUM_MSG) return PAM_CONV_ERR;
	struct pam_response *r = calloc((size_t)n, sizeof(*r));
	if (!r) return PAM_BUF_ERR;
	for (int i = 0; i < n; i++) {
		if (msg[i]->msg_style == PAM_PROMPT_ECHO_OFF) r[i].resp = strdup(password);
		if (msg[i]->msg_style == PAM_PROMPT_ECHO_ON || (msg[i]->msg_style == PAM_PROMPT_ECHO_OFF && !r[i].resp)) {
			for (int k = 0; k <= i; k++) {
				if (!r[k].resp) continue;
				explicit_bzero(r[k].resp, strlen(r[k].resp));
				free(r[k].resp);
			}
			free(r);
			return PAM_CONV_ERR;
		}
	}
	*out = r;
	return PAM_SUCCESS;
}

// The password up to the end of stdin.
static int read_password(void) {
	size_t n = 0;
	while (n < sizeof(password)) {
		const ssize_t k = read(STDIN_FILENO, password + n, sizeof(password) - n);
		if (k < 0 && errno == EINTR) continue;
		if (k < 0) return -1;
		if (k == 0) return memchr(password, 0, n) ? -1 : 0;
		n += (size_t)k;
	}
	return -1; // too long
}

int main(int argc, char **argv) {
	extern char **environ;
	static char *empty[] = {NULL};
	environ = empty; // it belongs to the caller
	(void)argv;
	for (int s = 1; s < NSIG; s++) signal(s, SIG_DFL);
	const struct passwd *pw = getpwuid(getuid());
	if (argc != 1 || !pw || isatty(STDIN_FILENO)) return CANNOT_TELL;
	char *user = strdup(pw->pw_name);
	if (!user || read_password() < 0) return CANNOT_TELL;

	const struct pam_conv conv = {converse, NULL};
	pam_handle_t *pam = NULL;
	if (pam_start("klara", user, &conv, &pam) != PAM_SUCCESS) return CANNOT_TELL;
	const int rc = pam_authenticate(pam, 0);
	pam_end(pam, rc);
	explicit_bzero(password, sizeof(password));
	switch (rc) {
	case PAM_SUCCESS:
		return RIGHT;
	case PAM_AUTH_ERR:
	case PAM_USER_UNKNOWN:
	case PAM_MAXTRIES:
		openlog("klara-checkpass", LOG_PID, LOG_AUTH);
		syslog(LOG_NOTICE, "wrong password for %s", user);
		sleep(2); // guessing takes time
		return WRONG;
	}
	return CANNOT_TELL;
}
