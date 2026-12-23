#!/bin/bash
# 打包并上传 TestFlight：tools/testflight.sh <构建号>（必须比上一次大）
# 要先写好 Private/release.env：TEAM_ID、BUNDLE_ID、PROFILE（App Store 描述文件名）、ASC_KEY_ID、ASC_ISSUER；
# 上传密钥放 ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
set -euo pipefail
cd "$(dirname "$0")/.."
B=${1:?用法: testflight.sh <构建号>}
source Private/release.env
O=$(mktemp -d); mkdir "$O/bin"; ln -s /usr/bin/rsync "$O/bin/rsync"   # Homebrew 的 rsync 会让导出失败，只把它换成系统自带的
export PATH="$O/bin:/opt/homebrew/bin:$PATH"
cat >"$O/export.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>manual</string>
<key>signingCertificate</key><string>iPhone Distribution</string>
<key>provisioningProfiles</key><dict><key>$BUNDLE_ID</key><string>$PROFILE</string></dict>
<key>uploadSymbols</key><true/><key>testFlightInternalTestingOnly</key><${INTERNAL_ONLY:-true}/>
</dict></plist>
P
xcodegen generate >/dev/null
# 输出写文件再挑着看：直接接 grep 时管道堵过，xcodebuild 会一直卡着
run() { local k=$1 l="$O/$2.log"; shift 2; local rc=0; "$@" >"$l" 2>&1 </dev/null || rc=$?; grep -E "$k" "$l" || true; [ $rc = 0 ] || { echo "失败（$rc），日志 $l"; tail -15 "$l"; exit $rc; }; }
run "error:|ARCHIVE" archive xcodebuild -project HomeConsole.xcodeproj -scheme HomeConsole -configuration Release -destination 'generic/platform=iOS' -archivePath "$O/a.xcarchive" CURRENT_PROJECT_VERSION="$B" archive
run "error|EXPORT" export xcodebuild -exportArchive -archivePath "$O/a.xcarchive" -exportOptionsPlist "$O/export.plist" -exportPath "$O/ipa"
run "ERROR|SUCCEEDED|No errors" upload xcrun altool --upload-app -f "$O/ipa/HomeConsole.ipa" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER"
