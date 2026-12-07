#!/bin/zsh
# OpenCLI 自建版：跟上游正式版同步，并更新 Dia 加载的扩展文件夹（孙毅 2026-12-07 定）
#
# 用法：
#   sync.sh          检查上游有没有新正式版（v 开头的标签）。有就合进 main、跑测试、构建扩展、
#                    推到 GitHub、更新 Dia 加载的文件夹，再用飞书私信孙毅点一下「重新加载」。
#   sync.sh deploy   不合并，只按当前代码重新构建，并更新 Dia 加载的文件夹（第一次安装时用）。
#
# 由 launchd 任务 com.sunyi.opencli-dia-sync 每 6 小时跑一次。说明见同目录 README.md。

export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$HOME/bin:$HOME/Tools/bin
REPO=${OPENCLI_REPO:-$HOME/dev/OpenCLI}
OUT=${OPENCLI_DIA_EXT:-$HOME/dev/opencli-dia-extension}     # Dia 加载的就是这个文件夹，别手改
LOG=${OPENCLI_SYNC_LOG:-$HOME/Library/Logs/opencli-dia-sync.log}
STATE=${OPENCLI_SYNC_STATE:-$HOME/Library/Logs/opencli-dia-sync.notified}
NOTIFY=${OPENCLI_SYNC_NOTIFY:-$HOME/.claude/feishu-notify/notify.sh}   # 测试时可换成别的程序
FIX='No group with (?:specified )?id'                         # 我们的修复，构建结果里必须有这句

log() { print -r -- "$(date '+%F %T') $*" >> $LOG; }

# 同一个问题只私信一次
notify_once() {   # $1 去重键  $2 正文
  [ "$(cat $STATE 2>/dev/null)" = "$1" ] && return 0
  print -r -- "$1" > $STATE
  [ -x $NOTIFY ] && $NOTIFY "$2" >> $LOG 2>&1
}

fail() {          # $1 去重键  $2 一句话原因
  log "失败：$2"
  notify_once "$1" "**【Claude · OpenCLI 自建版】自动同步上游新版没成功；Dia 里还是原来那份，照常能用**

**卡在哪**：$2

**要你做什么**：不急。下次开 Claude 会话时说一句「OpenCLI 自建版同步失败了，看一下」，会话会按源码里的 dashi/README.md 处理。在飞书里回复这个机器人，会话收不到。"
  exit 1
}

# 测试并构建扩展。返回 0 成功；1 装依赖失败；2 测试没过；3 构建失败；4 构建结果里找不到我们的修复
build() {
  npm ci --no-audit --no-fund --loglevel=error >> $LOG 2>&1 || return 1
  npx vitest run --project extension >> $LOG 2>&1 || return 2
  ( cd extension && npm ci --no-audit --no-fund --loglevel=error && npx tsc --noEmit && npm run build ) >> $LOG 2>&1 || return 3
  grep -qF "$FIX" extension/dist/background.js || return 4
  # 装依赖时会顺手重新生成一些文件；除了扩展构建结果，其余改动都还原
  git diff --name-only | grep -v '^extension/dist/' | while read -r f; do git checkout -q -- "$f"; done
  return 0
}

# 把扩展复制到 Dia 加载的文件夹：先复制到临时文件夹，写好了再整个换上去
deploy() {
  local tmp=$OUT.tmp.$$
  rm -rf $tmp && mkdir -p $tmp || return 1
  rsync -a --exclude node_modules --exclude src --exclude store-assets --exclude scripts \
    --exclude 'package*.json' --exclude tsconfig.json --exclude vite.config.ts --exclude README.md \
    extension/ $tmp/ || return 1
  [ -f $tmp/manifest.json ] && [ -f $tmp/dist/background.js ] || return 1
  # 版本号后面加 -dia，在 Dia 的扩展页面一眼认出是自建版
  node -e 'const fs=require("fs"),f=process.argv[1],m=JSON.parse(fs.readFileSync(f,"utf8"));m.version_name=m.version+"-dia";fs.writeFileSync(f,JSON.stringify(m,null,2)+"\n")' $tmp/manifest.json || return 1
  # 扩展文件和 Dia 正在用的一模一样（上游只改了命令行），就不换、不打扰孙毅
  if [ -d $OUT ] && diff -rq $tmp $OUT >/dev/null 2>&1; then rm -rf $tmp; return 2; fi
  [ -d $OUT ] && { rm -rf $OUT.old; mv $OUT $OUT.old || return 1; }
  mv $tmp $OUT && rm -rf $OUT.old
}

# 新扩展要求的 opencli 命令行版本，本机装的够不够
cli_note() {
  local need have ok
  need=$(node -p 'require("./extension/package.json").opencli?.compatRange || ""' 2>/dev/null)
  have=$(opencli --version 2>/dev/null)
  [ -z "$need" ] || [ -z "$have" ] && return 0
  ok=$(node -e 'try{console.log(require("semver").satisfies(process.argv[1],process.argv[2])?"yes":"no")}catch(e){console.log("unknown")}' "$have" "$need")
  [ "$ok" = no ] && print -r -- "另外：新扩展要求 opencli 命令行 $need，本机装的是 $have，命令行也要升级，下次开会话时说一句「升级 opencli 命令行」。"
}

cd $REPO 2>/dev/null || fail "no-repo" "找不到源码文件夹 $REPO"
[ "$(git branch --show-current)" = main ] || fail "not-main" "源码不在 main 分支上"
[ -z "$(git status --porcelain)" ] || fail "dirty" "源码文件夹里有没提交的改动，自动同步不敢动"

if [ "${1:-}" = deploy ]; then
  build; r=$?
  [ $r = 0 ] || fail "deploy-build-$(git rev-parse --short HEAD)-$r" "按当前代码构建没通过（第 $r 步）"
  deploy; r=$?
  [ $r = 2 ] && { log "已按 $(git describe --tags --always) 重新构建，扩展和 Dia 正在用的一样，没换"; exit 0; }
  [ $r = 0 ] || fail "deploy-copy" "更新 Dia 加载的文件夹失败"
  log "已按 $(git describe --tags --always) 重新构建，并更新了 Dia 加载的文件夹"
  exit 0
fi

# 取上游更新；网络一时不通就下次再说，不打扰孙毅
git fetch -q upstream --tags >> $LOG 2>&1 || { log "取上游更新失败（可能是网络），下次再试"; exit 0; }
latest=$(git tag -l 'v*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1)
[ -n "$latest" ] || exit 0
git merge-base --is-ancestor $latest HEAD && exit 0          # 已经是最新正式版

log "上游出了新正式版 $latest，开始同步"
before=$(git rev-parse HEAD)
git merge -q --no-edit -m "chore(dashi): 合入上游正式版 $latest" $latest >> $LOG 2>&1 \
  || { git merge --abort; fail "merge-$latest" "上游新版 $latest 和我们的修复改到了同一处，自动合不上"; }

build; r=$?
if [ $r != 0 ]; then
  git reset -q --hard $before
  fail "build-$latest-$r" "合入 $latest 后没通过（第 $r 步。1 装依赖，2 测试，3 构建扩展，4 构建结果里找不到我们的修复）；已退回合并前"
fi
if [ -n "$(git status --porcelain extension/dist)" ]; then
  git add extension/dist && git commit -q -m "chore(dashi): 按 $latest 重新构建扩展"
fi
git push -q origin main >> $LOG 2>&1 || log "推到 GitHub 失败，下次同步时会一起推"
deploy; r=$?
if [ $r = 2 ]; then log "已同步到 $latest；这一版只改了命令行，扩展没变，不用重新加载"; exit 0; fi
[ $r = 0 ] || fail "deploy-$latest" "合入 $latest 后，更新 Dia 加载的文件夹失败"

ver=$(node -p 'require("./extension/manifest.json").version')
log "已同步到 $latest（扩展 $ver），等孙毅在 Dia 里点重新加载"
notify_once "done-$latest" "**【Claude · OpenCLI 自建版】上游出了新版，已自动更新好；要你在 Dia 里点一下「重新加载」**

**为什么**：OpenCLI 上游发了 $latest（扩展 $ver）。我们的修复已经合上去，测试通过、构建好了，但 Dia 不会自己换上新文件。

**怎么做**（Mac Studio 上，十几秒）：
1. 在 Dia 地址栏打开 dia://extensions
2. 找到「OpenCLI」那张卡片，版本号是 $ver-dia
3. 点卡片上的圆形箭头（重新加载）；找不到箭头就把开关关掉再打开

$(cli_note)

**做完之后**：不用回来告诉我。在飞书里回复这个机器人，会话收不到。"
