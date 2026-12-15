# ⚙️ AI-CICD-WorkFlow

![CI/CD](https://github.com/Galen-Chu/AI-CICD-WorkFlow/actions/workflows/ci-cd.yml/badge.svg)

> Continuous Integration / Continuous Deployment pipeline scaffold.

---

## 🏗️ Pipeline · 管線

```
[Push / PR] → Lint (ruff) ┐
                          ├→ Docker Build → Trivy 掃描 → Push to GHCR (main, +SBOM/provenance) → Deploy (pull + smoke test)
          → Test (pytest + coverage + pip-audit) ┘
          → CodeQL (SAST)
```

Lint 與 Test 平行執行；Docker 映像檔先在本機載入並以 Trivy 掃描，
通過 HIGH/CRITICAL 門檻後才以 commit SHA 為 tag 推送到 GHCR（附 SBOM 與
provenance 背書），deploy job 會拉取同一個映像檔並對 `/health` 做 smoke
test 後才繼續部署。

### 🛡️ DevSecOps Gates · 安全閘門

| Gate | 攔截點 | 說明 |
|------|--------|------|
| `pip-audit` | test job | 依賴漏洞（OSV，含傳遞依賴） |
| `Trivy` | docker-build job | 映像漏洞，HIGH/CRITICAL 且有修補版本即失敗（已知豁免記錄於 `.trivyignore`，附原因與移除條件） |
| `CodeQL` | 獨立 workflow | 靜態程式碼安全分析（security-extended 規則集） |
| SBOM + provenance | 推送時 | 映像附帶軟體物料清單與建置來源證明 |

---

## 📁 Structure · 結構

| Path | Purpose |
|------|---------|
| `src/app.py` | Minimal Flask app (`/`, `/health`) |
| `tests/` | pytest test suite |
| `Dockerfile` | Container image build |
| `.github/workflows/ci-cd.yml` | Pipeline definition |
| `.github/workflows/codeql.yml` | CodeQL SAST workflow |
| `.github/dependabot.yml` | Weekly dependency updates (pip / actions / docker) |
| `ruff.toml` | Lint + format configuration |
| `.dockerignore` | Docker build exclusions |

---

## 🚀 Local Development · 本地開發

```bash
pip install -r requirements-dev.txt
ruff check src tests        # lint
ruff format --check src tests  # format check（ruff format 可自動修正）
pytest -v --cov=src --cov-fail-under=80   # 測試 + 覆蓋率門檻
pip-audit -r requirements.txt   # 依賴漏洞掃描（OSV，含傳遞依賴）
python -m src.app
```

---

## 🐳 Docker

```bash
docker build -t ai-cicd-workflow .
docker run -p 8000:8000 ai-cicd-workflow
```

---

## 🚢 Deploy · 部署

The `deploy` job in `.github/workflows/ci-cd.yml` only runs on pushes to `main`
after lint, test, and docker-build all pass. `docker-build` pushes the image to
`ghcr.io/<owner>/<repo>:<sha>` using the built-in `GITHUB_TOKEN`（首次推送會自動建立
private package）。`deploy` 拉取同一個映像檔、驗證 `/health` 後才執行部署 ——
把 placeholder step 換成實際部署（SSH、cloud provider CLI 等），憑證一律存在
GitHub Actions secrets，切勿 commit 進 repo。

若 deploy 拉取映像檔時出現權限錯誤，到 GitHub 套件頁面 → Package settings →
Manage Actions access，把此 repo 加入並授權 Read 即可。

For a full CI/CD toolkit with lint, test, build, deploy, and rollback scripts,
see [program-g-code](https://github.com/Galen-Chu/program-g-code).

---

## 📝 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

---

## 👤 Author

**Galen Chu**

- GitHub: [@Galen-Chu](https://github.com/Galen-Chu)
- LinkedIn: [Galen Chu](https://www.linkedin.com/in/galen-chu-203590b5/)
