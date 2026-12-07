# 安装包与图床说明

## 1. 产物命名（固定名称，便于 `releases/latest/download` 永久链接）

| 文件 | 说明 |
| --- | --- |
| `lc-chromium-win-x64-offline-setup.exe` | Windows 离线安装包（内嵌完整 payload） |
| `lc-chromium-win-x64-online-setup.exe` | Windows 在线安装包（安装时下载 payload） |
| `lc-chromium-win-x64-payload.zip` | Windows 完整浏览器文件（供在线安装使用） |
| `lc-chromium-linux-x64-offline-installer.tar.gz` | Linux 离线安装包（payload + `install.sh`） |
| `lc-chromium-linux-x64-online-installer.sh` | Linux 在线安装脚本 |
| `lc-chromium-linux-x64-payload.tar.gz` | Linux 完整浏览器文件 |
| `lc-chromium-macos-arm64-offline-installer.zip` | macOS 离线安装包（`.app` + `install.command`） |
| `lc-chromium-macos-arm64-online-installer.command` | macOS 在线安装脚本（可双击） |
| `lc-chromium-macos-arm64-payload.tar.gz` | macOS 完整浏览器文件 |

每个安装包同时发布同名的 `.sha256` 校验文件。

## 2. Windows 安装器行为（本例最重要的定制）

`installers/windows/lc-chromium.nsi`：

1. 欢迎页 → **盘符选择页**：自动枚举 C: ~ Z: 中可用的盘符，下拉选择；
2. 安装目录固定为 `<所选盘符>:\lc-chromium`，**不会**安装到 `C:\Program Files`；
3. 解压 payload（离线版内嵌，在线版下载）；
4. 创建桌面快捷方式、开始菜单项、卸载程序与注册表卸载信息；
5. 卸载只删除该 `lc-chromium` 目录。

在线版下载顺序写死在安装包内的 PowerShell 脚本中：GitHub Releases → 图床备用地址。

## 3. 图床上传（`scripts/upload-imgbed.sh`）

- 服务：CloudFlare ImgBed / Sanyue ImgHub，基础地址 `https://img.legspcpd.qzz.io`
- 鉴权：`Authorization: Bearer <Token>`，Token 来自仓库 Secret `IMGBED_TOKEN`
- 小文件（≤ 16MB）：`POST /upload` 单次上传
- 大文件：分块上传
  1. `POST /upload?...&initChunked=true` → 返回 `uploadId`
  2. `POST /upload?...&chunked=true` 并发上传各分块（默认 3 路）
  3. `POST /upload?...&chunked=true&merge=true` → 返回 `src`，拼成 `publicUrl`
- 上传结果写入 `dist/meta/imgbed-<platform>.json`，Release 说明中引用为备用地址。

Token 只存在于 GitHub Secret 中，脚本不会打印 Token，仓库中不保存任何凭据。

## 4. 在线安装包里的 URL

- GitHub 地址固定为：
  `https://github.com/LegspCpd/lc-chromium/releases/latest/download/<payload 文件名>`
- 图床地址在构建时注入（本次构建上传后的 `publicUrl`）；
  若某次构建图床上传失败，在线安装包仍会通过 GitHub 下载。

## 5. 本地限制

安装包由 Actions 生成，**禁止**在本地执行 `makensis`、`curl` 下载 Chromium、或运行
任何构建脚本完成产物验证。验证方式：下载 Actions 产出的安装包到一台测试机安装运行。
