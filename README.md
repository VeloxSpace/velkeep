# Velkeep VPS Panel v6.2.14

[![OS](https://img.shields.io/badge/OS-Ubuntu%20%7C%20Debian-orange.svg)]()
[![Language](https://img.shields.io/badge/Language-Pure%20Bash-blue.svg)]()

纯 Bash VPS 面板，单文件、零常驻，Ubuntu / Debian。

## 功能

* **系统/网络**：BBR、日志/缓存清理、NextTrace
* **代理**：TCP/UDP 扩容、流媒体检测、SSH 登录/开机 TG 报警
* **流量/防御**：vnstat 统计/阈值报警、Bash 防爆破 / Fail2Ban
* **备份/恢复**：扫端口/大文件，选资产打包，跨机恢复（`vk restore`）

输入有格式校验，非法直接拦；公钥只认 `ssh-rsa`/`ssh-ed25519` 等前缀；TG Token 验证过才写入。

## 安装

```bash
bash <(curl -sL https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh)
```

装完输 `vk` 打开（`velkeep` 全名、旧命令 `velox` 都行）。

## 卸载

主菜单按 `U`。只删面板、防御脚本和面板的定时任务；vnstat 历史、Swap、主机名、你的定时任务默认保留，个别单独问、默认不删。

## 作者

* **GitHub**: [github.com/VeloxSpace](https://github.com/VeloxSpace)
* **Blog**: [222382.xyz](https://222382.xyz)
* **Telegram**: [@Velox95](https://t.me/Velox95)
