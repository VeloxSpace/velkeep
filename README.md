# Velkeep VPS Panel

[![Release](https://img.shields.io/github/v/release/VeloxSpace/velkeep?style=flat-square&color=22D3EE)](https://github.com/VeloxSpace/velkeep/releases)

[![OS](https://img.shields.io/badge/OS-Ubuntu%20%7C%20Debian-orange.svg)]()
[![Language](https://img.shields.io/badge/Language-Pure%20Bash-blue.svg)]()

纯 Bash VPS 面板，单文件、零常驻，Ubuntu / Debian。

![velkeep 面板主菜单](docs/menu.jpg)

*主菜单：23 个功能分五组，输编号进入，输 0 退出。*

## 菜单一览

| 分组 | 功能 |
| --- | --- |
| 一：系统运维 | 系统信息、磁盘占用、运行时间/负载、内存报告、CPU/内存监控 |
| 二：网络调优 | 代理核心管理、WARP/Argo 出站详情、BBR 加速、清理垃圾/释放内存、重启 VPS |
| 三：代理核心 | 流媒体解锁检测（VeloxUnlock）、IP 纯净度/风险检测、线路检测、SSH 登录 TG 报警/开机通知 |
| 四：防御/自动化 | 流量统计与阈值报警、Swap 管理、改主机名、系统维护/换内核、SSH 安全防御 |
| 五：备份/扫描 | 定时任务、Acme 证书、资产备份、全机资产扫描 |
| 其它 | `i` 升级、`U` 卸载、`0` 退出 |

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

---

**VeloxSpace** · [Blog](https://222382.xyz) · [Telegram](https://t.me/Velox95)

其它项目：[AetherCore](https://github.com/VeloxSpace/AetherCore) · [VeloxUnlock](https://github.com/VeloxSpace/VeloxUnlock) · [Polaris](https://github.com/VeloxSpace/Polaris) · [Shelf](https://github.com/VeloxSpace/Shelf) · [aegis-x](https://github.com/VeloxSpace/aegis-x)
