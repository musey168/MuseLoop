// 命令 musey 是 museloop 的命令行入口。
// 具体子命令见 docs/规格-接口.md，代码尚未开始实现，这里只保留可编译的骨架。
package main

import (
	"fmt"
	"os"
)

// version 由发布流程注入。
var version = "dev"

func main() {
	if len(os.Args) > 1 {
		switch os.Args[1] {
		case "version", "--version", "-v":
			fmt.Println("musey", version)
			return
		}
	}
	fmt.Fprintln(os.Stderr, "musey：引擎尚未实现，规格见 docs/规格-总览.md")
	os.Exit(1)
}
