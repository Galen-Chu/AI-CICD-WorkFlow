# 📐 Design · 設計方向與規格

> 本文件描述此 repo 的 CI/CD 設計決策與規格。已實作的行為以程式碼為準，
> 本文件與之同步維護；Roadmap 段落為尚未實作的規劃。

---

## 🎯 設計原則

1. **門檻前置**：品質與安全檢查發生在映像進入 registry 之前，部署發生在
   全部閘門通過之後。
2. **不可變交付物**：映像以 commit SHA 為 tag，一次建置到處引用；回滾即
   重新部署舊 SHA，不需要重建。
3. **最小權限**：每個 workflow / job 只宣告需要的 `permissions`；
   部署憑證放在 environment secrets，不進 repo。
4. **部署是受治理的動作**：production 環境有 required reviewer、分支限制
   與互斥（排隊不互砍）。

---

## 🔔 Triggers & Cadence · 觸發與節奏

**線上專案（Fly.io）什麼時候會更新？**

| 觸發 | 是否部署 | 說明 |
|---|---|---|
| push 到 main（非純文件變更） | ✅ 部署 | 全閘門 → 核可 → rolling 上線 |
| PR 到 main | ❌ | 只跑驗證（lint/test/build 掃描），不部署 |
| 純文件變更（`**.md`、`docs/**`）push | ❌ | 整條管線直接跳過 |
| 手動 dispatch deploy.yml | ✅ 部署 | 例行重部署或回滾（帶舊 SHA） |

**定期排程（皆為掃描性質，不會部署、不會動線上服務）：**

| 排程 | 頻率 | 動作 |
|---|---|---|
| CodeQL `schedule` | 每週一 03:23 UTC | 重新分析程式碼（偵測新規則/新漏洞） |
| Dependabot（pip / actions / docker） | 每週 | 檢查依賴更新 → 開 PR；**合併 PR 才會**觸發部署 |

**選擇性自動合併**（`dependabot-automerge.yml`）：dependabot 的 PR 若
**只動 `requirements-dev.txt`**（CI 工具，不進正式映像），在 CI/CD 與
CodeQL 雙綠後自動 squash 合併；其餘（正式依賴、Dockerfile、actions）
一律人工。自動合併後仍是一次 push 到 main——**部署閘門依然是人工核可**。

沒有任何每月排程；也沒有任何排程會直接更新線上服務——**唯一的部署路徑
是 push 到 main（經核可）或人工 dispatch**。

---

## 🏗️ 架構

```
[Push/PR to main] ─┬─ lint (ruff check + format)
                   ├─ test (pytest --cov-fail-under=80, pip-audit -r requirements.txt)
                   ├─ CodeQL (python, security-extended；每週排程加掃)
                   └─ docker-build
                        ├─ Stage 1: buildx load 到本機 + 匯出 GHA layer cache
                        ├─ Stage 2: Trivy 閘門（HIGH/CRITICAL 且有修補版即失敗）
                        └─ Stage 3 (僅 main push): 重建自 cache 推 GHCR，附 SBOM + provenance
                             └─ deploy（可複用 workflow，production 環境）
                                  ├─ required reviewer 核准
                                  ├─ docker pull GHCR:<sha>
                                  ├─ smoke test /health（15s 重試窗口）
                                  └─ 部署（placeholder，接真實目標）
```

- `ci-cd.yml`：主管線；concurrency 只取消 PR 的舊 run（main 上的 run 不砍，
  避免部署中斷頭）。
- `deploy.yml`：同時支援 `workflow_call`（CI 例行部署）與 `workflow_dispatch`
  （手動回滾，輸入舊 SHA + reason）。
- `codeql.yml`：獨立 SAST。

---

## 🛡️ 閘門規格

| 閘門 | 位置 | 失敗條件 |
|------|------|----------|
| ruff check / format | lint job | 任何 lint 或格式違規 |
| pytest | test job | 任何測試失敗 |
| 覆蓋率 | test job | `--cov-fail-under=80`（目前實際 ~90%） |
| pip-audit | test job | requirements.txt 解析樹（含傳遞依賴）有任一已知漏洞 |
| Trivy | docker-build | 映像有 HIGH/CRITICAL 且上游已提供修補版本的 CVE |
| CodeQL | codeql.yml | security-extended 規則集任何 alert（預設 fail on error 等級） |

**取捨記錄：**
- pip-audit 採 requirements-file 模式而非掃整個環境：避免誤掃 CI runner
  內建工具（如 pip 本身）的 advisory 造成的環境性誤判。
- Trivy `ignore-unfixed`：無修補版本的 CVE 擋了也無解，層級降到可見即可。
- `.trivyignore` 僅收錄有書面理由與移除條件的豁免（目前一條：
  CVE-2025-47273，官方 python:3.15-slim 基底 layer 的建置殘骸，詳見檔內註解）。

---

## 🌍 環境與核准

GitHub Environment **`production`**：

- **Required reviewer**：部署開始前需人工核准（Actions 頁面或
  `gh api` / pending deployments API）。
- **分支政策**：僅 `main` 可部署至 production。
- **Secrets**：真實部署目標的憑證放在 environment secrets（例：
  `DEPLOY_SSH_KEY`、`CLOUD_API_TOKEN`），與 repo 層級 secrets 分離。
- **互斥**：`concurrency: deploy-production`，排隊執行、不取消進行中的部署。

---

## 🏷️ 映像與回滾

- Tag 規則：`ghcr.io/<owner>/<repo>:<完整 commit SHA>`，不使用 `latest`。
- 每次推播附 **SBOM** 與 **provenance（mode=max）** 背書（GHCR 套件頁可見）。
- 回滾程序（Rollback runbook）：
  1. Actions → Deploy → Run workflow → 填入上一個健康版本的完整 SHA 與 reason。
  2. 核准 production 部署。
  3. 確認 smoke test 與新版本運行。
  4. 事後在 repo 開 issue 記錄事故與根因。

---

## 🔐 權限矩陣

| Workflow / job | contents | packages | security-events |
|---|---|---|---|
| ci-cd（預設） | read | — | — |
| docker-build | read | write | — |
| deploy.yml | read | read | — |
| codeql.yml | read | — | write |

---

## ✈️ Deployment · 部署目標（Fly.io · 已上線）

App `ai-cicd-workflow` 由 Fly Launch UI 建立（iad 美東區，256MB shared VM）。
選擇 Fly.io 的理由：原生支援以映像 tag/digest 部署（與不可變交付物設計對齊）、
第一級 `fly rollback`（與本 repo 的 SHA 回滾互補）、設定即程式碼。

Live URL：https://ai-cicd-workflow.fly.dev

**設定狀態機**：`FLY_API_TOKEN` 未設定時，deploy 步驟以 warning 跳過、管線維持
綠燈；設定後自動切換為實際部署 + live URL smoke test（60s 重試窗口）。

**所需 secrets**：

| Secret | 層級 | 說明 |
|---|---|---|
| `FLY_API_TOKEN` | repo（經 `secrets: inherit` 傳入 deploy workflow——被呼叫的 workflow 不會自動繼承 secrets） | `fly tokens create deploy -a ai-cicd-workflow`，僅部署範圍 |

GHCR 套件已設為 public（映像內容皆為公開程式碼），Fly 匿名即可拉取，
故不需 registry 憑證；若日後改回 private，於 repo 加 `DOCKER_AUTH_CONFIG`
（`{"auths":{"ghcr.io":{"auth":"<base64 USER:PAT>"}}}`，PAT 需 `read:packages`）。

**注意**：Launch UI 生成的 fly.toml 預設 `internal_port = 8080`，與 Dockerfile 的
gunicorn（8000）不符——併入時已修正為 8000，之後的部署才會健康。

**回滾的兩條路**：
1. 管 SHA（現有）：Dispatch deploy.yml 帶舊 SHA → 拉舊映像重新部署。
2. Fly 原生：`fly rollback -a ai-cicd-workflow`（回到上一個 release）。

---

## 🗺️ Roadmap（尚未實作）

- **合成監控**：`schedule:` workflow 定時打 https://galen-ai-cicd-workflow.fly.dev/health，失敗自動開 issue。
- **釋出自動化**：conventional commits + release-please，tag 觸發 Release 與 changelog。
- **Branch protection**：main 要求 PR 與狀態檢查（需 repo 設定，改為 PR 制開發）。
- **多架構映像**：buildx `platforms: linux/amd64,linux/arm64`。
