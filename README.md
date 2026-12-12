# UniServer · 通用轻量服务器面板

一个零依赖、跨发行版的通用服务器管理面板。一条命令在任意 CentOS / Rocky / Ubuntu / Debian 空服务器上装齐 **管理面板 + nginx + PHP-FPM + MySQL + Redis**，并提供 Web 面板与 Android 客户端，实现「一部手机管理所有云服务器」。

> 默认对外端口：**9900**。面板地址：`http://服务器IP:9900/__panel/`，站点同端口按路径或域名访问。

## ✨ 功能特性

- **系统监控**：CPU、内存、磁盘、负载、公网 IP、实时流量
- **站点管理**：可视化新建 / 删除站点，绑定域名，配置网站目录、运行目录、伪静态、PHP 开关
- **文件管理**：在线编辑、上传、下载、压缩/解压、复制、重命名、删除
- **Web 终端**：在线执行命令，危险命令自动拦截
- **数据库 / 服务**：MySQL、Redis、PHP-FPM 状态与管理
- **Android 客户端**：WebView 封装，支持多服务器切换、返回键回退、文件下载到 `Download/`

## 🚀 一键部署

把 `install_server.sh` 与 `uniserver.py` 放到同一目录，以 root 执行：

```bash
bash install_server.sh
```

默认 **对外端口 9900**、面板内网端口 8899、站点根目录 `/var/www/sites`。可自定义：

```bash
bash install_server.sh 8080              # 指定对外端口
bash install_server.sh 8080 /www/sites   # 指定对外端口 + 站点根目录
```

脚本为幂等设计：token 与数据库密码**只在首次生成**，重复执行会保留原值，可安全升级配置。

部署完成后会输出：

```
网站首页:    http://服务器IP:9900/
管理面板:    http://服务器IP:9900/__panel/
面板 token:  自动生成（已内置到面板，打开即用）
MySQL:       root / 自动生成密码
```

也可直接使用 `server_onekey_deploy.zip`（内含上述两个文件）。

## 📱 Android 客户端

- 现成安装包：`android/uni_panel.apk`
- 安装说明页：`android/uni_install.html`
- 源码目录：`android/`

默认预填了一台演示服务器（`http://103.250.173.165:9900`）。**Fork 后请把 `android/src/com/example/unipanel/MainActivity.java` 中的 `DEFAULT_SERVER` 改成你自己的服务器地址**，或在 App 内用右上角「⇄ 换服务器」按钮切换。

重新构建 APK（需 Android SDK，脚本会在缺少签名文件时自动生成调试签名）：

```bash
cd android && bash build.sh
```

## 📂 目录结构

```
.
├── install_server.sh          # 终极一键部署脚本
├── uniserver.py               # 面板服务端（零第三方依赖，内嵌 Web 面板）
├── panel_src.html             # Web 面板源码（uniserver.py 内嵌它）
├── server_onekey_deploy.zip   # 部署包（install_server.sh + uniserver.py）
└── android/                   # Android 客户端
    ├── uni_panel.apk          # 已签名安装包
    ├── uni_install.html       # 安装说明页
    ├── build.sh               # APK 构建脚本
    ├── AndroidManifest.xml
    ├── src/                   # Java 源码
    └── res/                   # 资源
```

## 🔐 安全说明

- 面板启用 token 鉴权，token 在首次部署时随机生成并写入 `/opt/uniserver/config.json`（权限 600），重复部署不会重置。
- 管理面板绑定 `127.0.0.1:8899`，仅通过 nginx 反代对外暴露，不直接监听公网。
- Web 终端内置危险命令拦截；伪静态配置采用白名单校验，nginx 校验失败会自动回滚。
- 请把 `config.json`、`db.conf`、`sites_conf.json`、`domains.json` 等运行时文件保存在服务器本地，**不要提交到代码仓库**。

## ⚠️ 免责声明

本项目仅用于个人服务器运维学习与便捷管理。请将服务部署在自有或已获授权的服务器上，遵守所在地区法律法规与服务商条款。作者不对使用本项目造成的任何损失负责。

## 📄 开源协议

[MIT License](LICENSE)
