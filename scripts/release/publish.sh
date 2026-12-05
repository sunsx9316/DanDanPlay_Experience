#!/bin/bash
set -euo pipefail

# 加载环境变量（GITEE_TOKEN / APP_SPECIFIC_PASSWORD 等）
# 注意: ~/.zshrc 是 zsh 启动文件，用 bash source 会被 oh-my-zsh 的非 zsh 防护逻辑终止整个脚本，
# 因此交给 zsh 子进程加载，只回捞发行所需的变量
load_release_env() {
    [ -f "${ZDOTDIR:-$HOME}/.zshrc" ] || return 0
    command -v zsh >/dev/null 2>&1 || return 0

    local line key
    while IFS= read -r line; do
        case "$line" in
            __RELEASE_ENV__*=*)
                line="${line#__RELEASE_ENV__}"
                key="${line%%=*}"
                export "$key=${line#*=}"
                ;;
        esac
    done < <(zsh -ic '
        for key in GITEE_TOKEN APPLE_ID APP_SPECIFIC_PASSWORD APPLE_TEAM_ID UPDATE_REPO_PATH ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH TESTFLIGHT_GROUP BUNDLE_ID; do
            value="${(P)key}"
            [ -n "$value" ] && print -r -- "__RELEASE_ENV__${key}=${value}"
        done
    ' 2>/dev/null || true)
}
load_release_env

# 可选的本机发布配置（API Key ID / Issuer ID / 测试组等，不含密钥内容）
RELEASE_ENV_FILE="${RELEASE_ENV_FILE:-$HOME/.appstoreconnect/release.env}"
if [ -f "$RELEASE_ENV_FILE" ]; then
    set -a
    # shellcheck disable=SC1090
    . "$RELEASE_ENV_FILE"
    set +a
fi

# 发布：DMG + GitHub Release + git tag + 更新仓库
# 用法: publish.sh <platform> <app_path> <short_version> <build> <changelog_file> [--testflight]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLATFORM="$1"
APP_PATH="$2"
SHORT_VERSION="$3"
BUILD="$4"
CHANGELOG_FILE="$5"
TESTFLIGHT_AUTO=0

if [ "${6:-}" = "--testflight" ]; then
    TESTFLIGHT_AUTO=1
fi

if [ -z "$PLATFORM" ] || [ -z "$APP_PATH" ] || [ -z "$SHORT_VERSION" ] || [ -z "$BUILD" ] || [ -z "$CHANGELOG_FILE" ]; then
    echo "用法: $0 <mac|ios|tvos> <app_path> <short_version> <build> <changelog_file> [--testflight]" >&2
    exit 1
fi

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION_TAG="${PLATFORM}-v${SHORT_VERSION}-${BUILD}"
# 更新仓库（dandanplay_mac_update）保持旧格式 vX.Y.Z
UPDATE_TAG="v${SHORT_VERSION}"

# 校验/创建版本 tag 并推送到 origin
# tag 必须指向当前 HEAD（版本号提交）。gh release create 在 tag 不存在时
# 会按远端默认分支 HEAD 自动建 tag，若版本号提交尚未推送就会指向旧提交，
# 所以 tag 一律由这里创建并推送，Release 阶段用 --verify-tag 只做校验。
ensure_version_tag() {
    local tag="$1" head remote_sha
    head="$(git rev-parse HEAD)"

    if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
        if [ "$(git rev-parse "$tag^{commit}")" != "$head" ]; then
            echo "错误: 本地 tag $tag 指向 $(git rev-parse --short "$tag")，当前 HEAD 是 $(git rev-parse --short HEAD)" >&2
            echo "  确认后可用 git tag -f $tag HEAD 修正" >&2
            exit 1
        fi
        echo "Tag $tag 已存在，指向当前提交"
    else
        git tag "$tag"
        echo "创建 tag $tag -> $(git rev-parse --short HEAD)"
    fi

    remote_sha="$(git ls-remote --tags origin "refs/tags/$tag" | awk 'NR==1{print $1}')"
    if [ -n "$remote_sha" ] && [ "$remote_sha" != "$head" ]; then
        echo "错误: 远端 tag $tag 已指向 ${remote_sha:0:7}，与当前 HEAD $(git rev-parse --short HEAD) 不一致" >&2
        echo "  确认远端 tag 位置后可用 git push --force origin $tag 修正" >&2
        exit 1
    fi

    git push origin "$tag"
}

if [ "$PLATFORM" = "mac" ]; then
    # 1. 创建/使用 DMG
    DMG_NAME="AniXPlayer-${SHORT_VERSION}-build${BUILD}.dmg"
    if [[ "$APP_PATH" == *.dmg ]]; then
        # 已有 DMG 也要按版本命名后上传，保证 Release 附件名与 check_version.json 的 URL 一致。
        DMG_DIR="$(dirname "$APP_PATH")"
        DMG_PATH="$DMG_DIR/$DMG_NAME"
        if [ "$APP_PATH" != "$DMG_PATH" ]; then
            cp -f "$APP_PATH" "$DMG_PATH"
        fi
        echo "使用已有 DMG: $DMG_PATH"
    else
        echo "=== 创建 DMG ==="
        "$SCRIPT_DIR/create_dmg.sh" "$APP_PATH" "$DMG_NAME"
        DMG_PATH="$(dirname "$APP_PATH")/$DMG_NAME"
        echo "DMG: $DMG_PATH"
    fi

    # 2. 推送版本号 commit 和 tag（tag 必须先于 Release 存在于远端）
    echo "=== Push 主仓库 ==="
    CURRENT_BRANCH=$(git branch --show-current)
    git push origin "$CURRENT_BRANCH"
    ensure_version_tag "$VERSION_TAG"

    # 3. GitHub Release（--verify-tag: 使用已推送的 tag，不再自动创建）
    echo "=== 创建 GitHub Release ==="
    gh release create "$VERSION_TAG" \
        --verify-tag \
        --title "$VERSION_TAG" \
        --notes-file "$CHANGELOG_FILE" \
        "$DMG_PATH"

    # 4. Gitee Release（打 tag，DMG 不传——通常超 100MB 限制）
    GITEE_TOKEN="${GITEE_TOKEN:-}"
    if [ -n "$GITEE_TOKEN" ]; then
        UPDATE_REPO="${UPDATE_REPO_PATH:-$REPO_ROOT/../dandanplay_mac_update}"
        GITEE_REMOTE=$(cd "$UPDATE_REPO" && git remote get-url origin 2>/dev/null || echo "")
        # 先去掉 .git 后缀再取最后两段，否则正则会把 .git 留在仓库名里导致 404。
        GITEE_REPO=$(echo "$GITEE_REMOTE" | sed -E 's|\.git$||' | sed -E 's|.*[:/]([^/]+/[^/]+)$|\1|')
        GITEE_BRANCH=$(cd "$UPDATE_REPO" && git branch --show-current)

        RELEASE_BODY=$(python3 -c "import sys,json; print(json.dumps(sys.stdin.read().strip(), ensure_ascii=False))" < "$CHANGELOG_FILE")

        echo "=== 创建 Gitee Release（仅打 tag，不传 DMG）==="
        GITEE_RELEASE_RESP=$(curl -sS -X POST "https://gitee.com/api/v5/repos/${GITEE_REPO}/releases" \
            -H "Content-Type: application/json" \
            -d "{\"access_token\":\"${GITEE_TOKEN}\",\"tag_name\":\"${UPDATE_TAG}\",\"name\":\"${VERSION_TAG}\",\"body\":${RELEASE_BODY},\"target_commitish\":\"${GITEE_BRANCH}\",\"prerelease\":false}")

        GITEE_RELEASE_ID=$(echo "$GITEE_RELEASE_RESP" | python3 -c "import sys,json; print(json.load(sys.stdin).get('id', ''))")

        if [ -z "$GITEE_RELEASE_ID" ] || [ "$GITEE_RELEASE_ID" = "" ]; then
            echo "警告: 创建 Gitee Release 失败: $GITEE_RELEASE_RESP" >&2
        else
            echo "Gitee Release 创建成功, id=$GITEE_RELEASE_ID"
        fi
    else
        echo "提示: 未设置 GITEE_TOKEN，跳过 Gitee Release"
    fi

    # 5. 更新 check_version.json
    echo "=== 更新 check_version.json ==="
    UPDATE_REPO="${UPDATE_REPO_PATH:-$REPO_ROOT/../dandanplay_mac_update}"
    if [ ! -d "$UPDATE_REPO/.git" ]; then
        echo "错误: 更新仓库不存在: $UPDATE_REPO" >&2
        echo "请设置 UPDATE_REPO_PATH 环境变量或克隆到默认路径" >&2
        exit 1
    fi

    DOWNLOAD_URL="https://github.com/sunsx9316/DanDanPlay_Experience/releases/download/${VERSION_TAG}/${DMG_NAME}"
    DESC=$(cat "$CHANGELOG_FILE" | python3 -c "import sys,json; print(json.dumps(sys.stdin.read().strip(), ensure_ascii=False))")

    cat > "$UPDATE_REPO/check_version.json" << EOF
{
  "url": "${DOWNLOAD_URL}",
  "version": "${BUILD}",
  "shortVersion": "${SHORT_VERSION}",
  "desc": ${DESC},
  "hash": "",
  "forceUpdate": false
}
EOF

    # 6. 提交 + tag + push 更新仓库
    echo "=== 推送更新仓库 ==="
    cd "$UPDATE_REPO"
    git add check_version.json
    git commit -m "[update]更新${SHORT_VERSION}版本"
    git tag "$UPDATE_TAG"
    git push origin HEAD
    git push origin "$UPDATE_TAG" 2>/dev/null || echo "更新仓库 Tag 可能已存在，跳过 push"
    cd "$REPO_ROOT"

    echo "=== 发布完成 ==="
    echo "Release: $(gh release view "$VERSION_TAG" --json url -q '.url')"
    echo ""
    echo "=== 更新日志 ==="
    cat "$CHANGELOG_FILE"

elif [ "$PLATFORM" = "ios" ] || [ "$PLATFORM" = "tvos" ]; then
    if [[ "$APP_PATH" != *.ipa ]]; then
        echo "错误: iOS/tvOS 需要 .ipa 文件，收到: $APP_PATH" >&2
        exit 1
    fi

    # App Store Connect 上传凭证（与 Mac 公证共用 Apple ID 和 App 专用密码）
    # 统一使用环境变量: Xcode 17+ 的 altool 读取 keychain 条目可能失效
    APPLE_ID="${APPLE_ID:-jimhuang099@gmail.com}"
    if [ -z "${APP_SPECIFIC_PASSWORD:-}" ]; then
        echo "错误: 未设置 APP_SPECIFIC_PASSWORD（App 专用密码）" >&2
        echo "  请在 ~/.zshrc 中设置并 export: export APP_SPECIFIC_PASSWORD=xxxx-xxxx-xxxx-xxxx" >&2
        exit 1
    fi
    ASC_CRED="@env:APP_SPECIFIC_PASSWORD"

    echo "=== 校验 App Store Connect 凭证 ==="
    xcrun altool --validate-app -f "$APP_PATH" -t "$PLATFORM" -u "$APPLE_ID" -p "$ASC_CRED" --output-format xml

    echo "=== 上传 App Store Connect ==="
    xcrun altool --upload-app -f "$APP_PATH" -t "$PLATFORM" -u "$APPLE_ID" -p "$ASC_CRED" --output-format xml

    # Tag + push 主仓库
    echo "=== Tag 主仓库 ==="
    ensure_version_tag "$VERSION_TAG"

    if [ "$TESTFLIGHT_AUTO" = "1" ]; then
        echo "=== TestFlight 自动分发 ==="
        if [ -z "${ASC_KEY_ID:-}" ] || [ -z "${ASC_ISSUER_ID:-}" ]; then
            echo "警告: 未设置 ASC_KEY_ID / ASC_ISSUER_ID，跳过 TestFlight 自动分发" >&2
        else
            TF_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
            if [ ! -f "$TF_KEY_PATH" ]; then
                echo "警告: 找不到 API Key: ${TF_KEY_PATH}，跳过 TestFlight 自动分发" >&2
            else
                TF_LOG="/tmp/testflight_${PLATFORM}_${BUILD}.log"
                TF_GROUP="${TESTFLIGHT_GROUP:-Public}"
                TF_BUNDLE="${BUNDLE_ID:-com.anixplayer.ios}"
                nohup env \
                    ASC_KEY_ID="$ASC_KEY_ID" \
                    ASC_ISSUER_ID="$ASC_ISSUER_ID" \
                    ASC_KEY_PATH="$TF_KEY_PATH" \
                    BUNDLE_ID="$TF_BUNDLE" \
                    TESTFLIGHT_GROUP="$TF_GROUP" \
                    "$SCRIPT_DIR/testflight_public.sh" "$BUILD" --whats-new-file "$CHANGELOG_FILE" \
                    >"$TF_LOG" 2>&1 &
                TF_PID=$!
                disown "$TF_PID" 2>/dev/null || true
                echo "TestFlight 自动分发已后台启动（pid ${TF_PID}），审核通过后自动发布到 ${TF_GROUP}"
                echo "分发日志: $TF_LOG"
            fi
        fi
    fi

    echo "=== 发布完成 ==="
    if [ "$TESTFLIGHT_AUTO" = "1" ]; then
        echo "App 已上传；TestFlight 分发在后台继续，无需手动操作"
    else
        echo "App 已上传至 App Store Connect，请在 App Store Connect 中完成提审"
    fi
    echo ""
    echo "=== 更新日志 ==="
    cat "$CHANGELOG_FILE"
fi
