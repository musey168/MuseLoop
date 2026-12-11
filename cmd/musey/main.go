// 命令 musey 是 museloop 的命令行入口。
// 本票只有 init / doctor / serve 三个子命令与健康探针，规格见 docs/规格-接口.md。
package main

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"os"
	"time"

	"github.com/musey168/museloop/internal/config"
	"github.com/musey168/museloop/internal/doctor"
	"github.com/musey168/museloop/internal/server"
	"github.com/musey168/museloop/internal/store"
)

// version 由发布流程注入。
var version = "dev"

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(1)
	}
	switch os.Args[1] {
	case "version", "--version", "-v":
		fmt.Println("musey", version)
	case "init":
		runInit()
	case "doctor":
		runDoctor()
	case "serve":
		runServe()
	case "help", "-h", "--help":
		usage()
	default:
		fmt.Fprintf(os.Stderr, "未知命令：%s\n", os.Args[1])
		usage()
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, `musey <命令>

可用命令：
  init     生成用户层与仓库层两份配置骨架
  doctor   体检：codex、git、配置、磁盘与内存
  serve    启动引擎（HTTP 只绑 127.0.0.1:7878）
  version  打印版本`)
}

func runInit() {
	cwd, _ := os.Getwd()
	results, err := config.WriteSkeletons(config.UserConfigPath(), config.RepoConfigPath(cwd))
	if err != nil {
		fmt.Fprintln(os.Stderr, "musey init 失败："+err.Error())
		os.Exit(1)
	}
	for _, r := range results {
		if r.Created {
			fmt.Printf("已生成：%s\n", r.Path)
		} else {
			fmt.Printf("已存在，跳过：%s\n", r.Path)
		}
	}
	fmt.Println("下一步：按注释填好待填项，再运行 musey doctor 体检。")
}

func runDoctor() {
	cwd, _ := os.Getwd()
	checks := doctor.Run(config.UserConfigPath(), config.RepoConfigPath(cwd))
	hasFail := false
	for _, c := range checks {
		fmt.Printf("[%s] %s：%s\n", c.Level, c.Name, c.Detail)
		if c.Next != "" {
			fmt.Printf("        下一步：%s\n", c.Next)
		}
		if c.Level == doctor.Fail {
			hasFail = true
		}
	}
	if hasFail {
		os.Exit(1)
	}
}

func runServe() {
	cwd, _ := os.Getwd()
	if _, err := config.Load(config.UserConfigPath(), config.RepoConfigPath(cwd)); err != nil {
		fmt.Fprintln(os.Stderr, "启动失败："+err.Error())
		fmt.Fprintln(os.Stderr, "下一步：运行 musey doctor 查看配置问题，或按对应配置文件注释修正该键。")
		os.Exit(1)
	}

	// 首次启动即建表并迁移；数据库路径默认在用户配置目录，可用 MUSELOOP_DB 覆盖。
	dbPath := os.Getenv("MUSELOOP_DB")
	if dbPath == "" {
		dbPath = store.DefaultPath()
	}
	st, err := store.Open(context.Background(), dbPath)
	if err != nil {
		fmt.Fprintln(os.Stderr, "打开状态库失败："+err.Error())
		fmt.Fprintln(os.Stderr, "下一步：确认数据库路径可写，或用 MUSELOOP_DB 指定其它路径。")
		os.Exit(1)
	}
	defer st.Close()
	if err := st.Migrate(context.Background()); err != nil {
		fmt.Fprintln(os.Stderr, "数据库迁移失败："+err.Error())
		os.Exit(1)
	}
	ver, _ := st.CurrentVersion(context.Background())
	fmt.Printf("状态库：%s（迁移版本 %d，WAL 已启用）\n", st.Path(), ver)

	engine := server.NewEngine(version)
	go server.TickEvery(engine, 30*time.Second)

	ln, err := net.Listen("tcp", server.ListenAddr)
	if err != nil {
		fmt.Fprintf(os.Stderr, "监听 %s 失败：%v\n下一步：确认 7878 端口未被占用。\n", server.ListenAddr, err)
		os.Exit(1)
	}
	fmt.Printf("musey 引擎已启动：监听 %s（只绑本机回环），健康探针 GET /api/v1/health\n", server.ListenAddr)
	if err := http.Serve(ln, engine.Handler()); err != nil {
		fmt.Fprintln(os.Stderr, "服务异常退出："+err.Error())
		os.Exit(1)
	}
}
