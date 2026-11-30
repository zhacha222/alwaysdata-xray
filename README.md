# alwaysdata-xray

在 [alwaysdata](https://www.alwaysdata.com/) 免费版上，一条命令部署一个 **VLESS over XHTTP** 节点。

```
客户端 --HTTPS :443--> alwaysdata 站点代理 --HTTP--> 本机 Xray --> 互联网（法国 IP 出口）
```

免费托管只放行 HTTP(S)，WireGuard / Hysteria2 / 普通 TCP-UDP 协议都用不了，
所以用 Xray 的 XHTTP 传输把 VLESS 流量裹进 HTTPS 请求里，借站点的证书和 443 端口对外。

> ⚠️ **风险提示**：alwaysdata 免费版官方条款禁止代理和需要 24/7 无人运行的程序，
> 账号随时可能被暂停。只适合当随时可弃的备用节点，重要用途请用正经 VPS。
> 另外免费账号 **120 天不登录后台会被自动暂停**（登录一次即可恢复，节点会跟着回来）。

## 快速开始

**1. 开 SSH**：alwaysdata 面板 → `Remote access → SSH`，确认账号有 SSH 用户；
想要免密就在 `Account → SSH keys` 里加一把公钥。

**2. SSH 登录后跑一键脚本**：

```bash
ssh <账号>@ssh-<账号>.alwaysdata.net
curl -fsSL https://raw.githubusercontent.com/zhacha222/alwaysdata-xray/main/install.sh | bash
```

脚本做完这些事：

- 下载最新版 Xray（含预发布版，原因见脚本注释），按官方 `.dgst` 做 SHA-256 校验
- 生成 `secrets.env`（UUID + 随机 XHTTP 路径）和 `start.sh`，并校验配置
- **直接打印节点链接，并保存一份到 `~/xray/link.txt`**

重复运行是安全的：只升级 Xray 和脚本，UUID 不变、链接不变。

**3. 面板把站点指过来**（只做一次）：`Web → Sites` → 编辑 `<账号>.alwaysdata.net`

| 字段 | 值 |
| --- | --- |
| 类型 Type | **User program** |
| 命令 Command | `/home/<账号>/xray/start.sh` |
| 工作目录 Working directory | **`xray`（只填相对目录名！）** |

> ⚠️ 最大的坑：工作目录**千万别填绝对路径**。面板会自动在前面拼 `/home/<账号>/`，
> 填 `/home/<账号>/xray` 会变成 `/home/<账号>/home/<账号>/xray`，
> 上游启动直接报 `No such file or directory`，站点返回 “Upstream not ready”。

保存并重启站点。浏览器打开 `https://<账号>.alwaysdata.net/` 显示 **404 是正常的**
（Xray 不是网页服务）；在面板 `Advanced → Processes` 里能看到
`./xray run -c config.json` 在跑就说明起来了。

**4. 把打印出的 `vless://…` 链接导入客户端，完成。**

## 客户端

XHTTP 需要 Xray 内核的客户端：

| 客户端 | 内核 | 可用 |
| --- | --- | --- |
| v2rayNG、Happ、v2RayTun、Streisand | Xray | ✅ |
| Hiddify、NekoBox 等 | sing-box | ⚠️ 对 XHTTP 支持不好，可能连不上 |

链接里已经带了 `mode=packet-up`：alwaysdata 的代理会打断 `stream-up` / `stream-one`，
只能用 `packet-up`，别改。

## 日常维护

```bash
# 找回节点链接（存在服务器磁盘上）
ssh <账号>@ssh-<账号>.alwaysdata.net 'cat ~/xray/link.txt'

# 更新 Xray（重跑安装脚本，再去面板重启站点，链接不变）
curl -fsSL https://raw.githubusercontent.com/zhacha222/alwaysdata-xray/main/install.sh | bash

# 换新链接（链接泄露时）：删掉密钥后重跑安装，再重启站点
ssh <账号>@ssh-<账号>.alwaysdata.net 'rm ~/xray/secrets.env'

# 卸载：先在面板把站点类型改回去，再运行
bash uninstall.sh
```

## 文件说明

| 文件 | 说明 |
| --- | --- |
| `install.sh` | 一键安装脚本（自包含：在服务器上生成其余全部文件） |
| `uninstall.sh` | 卸载脚本（删除 `~/xray`） |
| 服务器上的 `start.sh` | 由 install.sh 生成：读面板给的 `$IP`/`$PORT` 和 `secrets.env`，现拼 Xray 配置并拉起 Xray |
| 服务器上的 `secrets.env` | UUID 和 XHTTP 路径，**不要提交到任何仓库** |
| 服务器上的 `link.txt` | 节点链接的磁盘副本，权限 600 |

## 致谢

方案思路来自 [AppsGanin/alwaysdata-xray](https://github.com/AppsGanin/alwaysdata-xray)，
本仓库是按 2026-11-30 的最新 Xray 版本重写的一键版本：单文件自包含、部署完直接打印
并落盘保存节点链接，并补上了工作目录相对路径这个坑的说明。
