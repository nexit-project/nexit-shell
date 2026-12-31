package bus

import (
	"fmt"
	"os"
)

func cgroupFile(pid uint32) ([]byte, error) {
	return os.ReadFile(fmt.Sprintf("/proc/%d/cgroup", pid))
}
