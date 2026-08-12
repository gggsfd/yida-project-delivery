# OpenYida Skill Workspace

本仓库是 `yida-project-delivery` skill 的唯一源码目录。

## 目录职责

- `skills/yida-project-delivery/`：唯一允许人工编辑的 skill 源码。
- `tooling/validate-skills.ps1`：静态校验源码或安装副本。
- `tooling/install-skills.ps1`：单向同步到 Codex 和 Kimi。
- `.state/`：本机安装状态与回滚备份，不提交 Git。

不要直接修改以下安装副本：

- `C:\Users\123\.codex\skills\yida-project-delivery`
- `C:\Users\123\.kimi\skills\yida-project-delivery`

## 日常使用

在仓库根目录执行：

```powershell
# 修改前或提交前校验源码
.\tooling\validate-skills.ps1

# 只检查两个安装副本是否与源码一致
.\tooling\install-skills.ps1 -Mode Check

# 校验并同步到 Codex 与 Kimi
.\tooling\install-skills.ps1 -Mode Install
```

如果安装副本曾被直接修改，安装器会报告 `Drifted` 并停止，避免误覆盖。
确认这些改动不需要保留时才使用：

```powershell
.\tooling\install-skills.ps1 -Mode Install -Force
```

安装过程只会在目标目录旁创建一个短生命周期的 staging 目录；无论成功或失败都会自动清理。旧副本的回滚备份保存在 D 盘仓库的 `.state/backups/`，每个目标最多保留 3 份。

## 推荐维护流程

1. 只编辑 `skills/yida-project-delivery/`。
2. 运行 `validate-skills.ps1`。
3. 提交并推送 Git。
4. 运行 `install-skills.ps1 -Mode Install`。
5. 运行 `install-skills.ps1 -Mode Check`，确认两个目标均为 `Synchronized`。

