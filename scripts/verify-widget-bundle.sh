#!/bin/bash
# App Intents 的 JSON 存在不代表 Release 可执行文件中保留了对应 Swift 类型。
set -euo pipefail
app="${1:?请指定已构建的 Hourcade.app 路径}"
for bundle in "$app" "$app/Contents/PlugIns/HourcadeWidgets.appex"; do
    contents="$bundle/Contents"
    metadata="$contents/Resources/Metadata.appintents/extract.actionsdata"
    binary="$contents/MacOS/$(plutil -extract CFBundleExecutable raw "$contents/Info.plist")"
    arches=$(lipo -archs "$binary")
    for intent in LargeWidgetIntent MediumWidgetIntent; do
        plutil -extract "actions.$intent" json -o - "$metadata" >/dev/null
        for arch in $arches; do
            if ! strings -arch "$arch" "$binary" | grep -Fx "$intent" >/dev/null; then
                echo "缺少组件配置类型 $(basename "$bundle") / $arch / $intent" >&2
                exit 1
            fi
        done
    done
done
echo '主应用和组件扩展均包含两种组件的配置定义与类型名称。'
