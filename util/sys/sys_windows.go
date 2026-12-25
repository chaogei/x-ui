//go:build windows

package sys

import (
	"github.com/shirou/gopsutil/v4/net"
)

// Windows 没有 procfs 可读，与 darwin 一样走 gopsutil 的连接枚举。
// 没有本文件时 web/service 在 Windows 上编译失败（undefined: GetTCPCount），
// 而 CI 只跑 ubuntu-latest，这道断裂在流水线里完全不可见。
func GetTCPCount() (int, error) {
	stats, err := net.Connections("tcp")
	if err != nil {
		return 0, err
	}
	return len(stats), nil
}

func GetUDPCount() (int, error) {
	stats, err := net.Connections("udp")
	if err != nil {
		return 0, err
	}
	return len(stats), nil
}
