# OpenCLI 自建版（孙毅）

这是 [jackwener/opencli](https://github.com/jackwener/opencli) 的 Fork，只为一件事：
让 OpenCLI 浏览器扩展在 Dia 里不再「后台窗口一关就卡住」。2026-12-07 建。

## 改了什么

- 上游的扩展只认 Chrome 的报错原话「No group with id」。Dia 对已经关掉的标签组说的是
  「No group with specified id」，扩展认不出来，就一直记着那个作废的标签组，之后所有
  `opencli browser …` 命令都报这句错，只能关开扩展或重启 Dia 才好。
- 修复：`extension/src/background.ts` 里 `isMissingTabGroupError` 多认一种说法；
  `extension/src/background.test.ts` 加了一个测试（改之前这个测试失败，改之后通过）。
- 核对过 Dia 程序里的原话：标签页、窗口找不到时，Dia 的说法和 Chrome 一样，只有标签组这一句不同。

## 放在哪

| 东西 | 位置 |
|---|---|
| 源码（本仓库） | `~/dev/OpenCLI`，GitHub 上是 `chuspeeism/OpenCLI` |
| Dia 加载的扩展文件夹 | `~/dev/opencli-dia-extension`（由 `dashi/sync.sh` 生成，别手改） |
| 自动同步程序 | `dashi/sync.sh` |
| 定时任务 | `~/Library/LaunchAgents/com.sunyi.opencli-dia-sync.plist`，每 6 小时跑一次 |
| 日志 | `~/Library/Logs/opencli-dia-sync.log` |

- `opencli` 命令行本身没改，照旧从 npm 装（`@jackwener/opencli`）。
- 分支：`main` = 上游最新正式版（`v` 开头的标签）+ 我们的修复。上游的开发分支 `upstream/main`
  不跟，只跟正式版。

## 自动同步怎么工作

`dashi/sync.sh` 每 6 小时：

1. 取上游标签，看有没有比我们新的正式版；没有就结束。
2. 有就合进 `main`，跑扩展的全部测试，构建扩展，并确认构建结果里还有我们的修复。
3. 推到 GitHub，把构建好的扩展换进 `~/dev/opencli-dia-extension`。
4. 扩展文件真的变了，才飞书私信孙毅在 Dia 的扩展页面点一下「重新加载」；上游只改了命令行、扩展没变的版本，只记日志，不打扰他。

合不上、测试没过、构建失败时：退回合并前，Dia 那份不动，飞书私信孙毅一次（同一个问题只发一次）。
网络不通只记日志，下次再试。

## 手动操作

```bash
zsh ~/dev/OpenCLI/dashi/sync.sh          # 立刻检查并同步一次
zsh ~/dev/OpenCLI/dashi/sync.sh deploy   # 不合并，只按当前代码重新构建并更新 Dia 那份
```

同步失败需要人来合时：在 `~/dev/OpenCLI` 里 `git merge <新标签>`，解决冲突（保住
`isMissingTabGroupError` 里的 `(?:specified )?`），跑 `npx vitest run --project extension`，
提交、推送，再跑一次 `sync.sh deploy`。

## 退回商店版

在 Dia 的扩展页面移除这个自建版，再从 Chrome 应用商店重新装 OpenCLI，
然后 `launchctl bootout gui/$(id -u)/com.sunyi.opencli-dia-sync` 停掉定时任务。
