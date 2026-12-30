# LINE 木馬檢查與清除工具

有人用 LINE 傳來「稅務審查通告」或「違規人員稽查名單」，還叫你**用電腦打開**？那很可能是木馬。

這個工具可以檢查 Windows 電腦有沒有中這一版木馬，並協助清除。它來自 2026 年 12 月的一次真實中毒處理。

> [!IMPORTANT]
> 木馬能拿到電腦的最高權限。清除後**一定要更改密碼**；公司電腦或存有重要資料的電腦，仍建議備份後重灌。

## 懷疑中毒，先做這三件事

1. **斷網**：拔掉網路線、關閉 Wi-Fi。
2. **用手機登出電腦版 LINE**：到「設定 → 我的帳號 → 登入中的裝置」全部登出，再更改密碼。
3. **通知 LINE 好友**：不要打開你傳過的檔案。

## 只刪掉 LINE 下載的 ZIP 沒有用

ZIP 只是把木馬送進電腦的「包裹」。**只要打開過裡面的檔案，木馬就可能已經裝進系統**，每次開機都會自動執行。這時刪掉 ZIP、清空資源回收筒或移除 LINE，都清不掉它。

- **只下載、沒打開過**：刪掉 ZIP 並清空資源回收筒，再用本工具檢查一次。
- **打開過，或不確定**：當作已經中毒，照下面的步驟檢查和清除。

防毒軟體顯示沒問題，也不能當作已經清乾淨。在這次案例中，Windows 內建的 Microsoft Defender 和趨勢 PC-cillin 都沒有清掉木馬。其中一個原因是，木馬會把自己所在的位置設為 Defender 不掃描。

## 手機會受影響嗎？

**不會。**這個工具只在 Windows 電腦上執行，不會更動手機。這一版木馬也是 Windows 程式，無法在 iPhone 或 Android 上執行；在手機上收到或點過那個 ZIP，直接刪掉即可。

但如果電腦中毒，手機上的帳號仍要處理：

- LINE 帳號是共用的，請用手機把「登入中的裝置」全部登出，再更改密碼。
- 在中毒電腦上登入過的 Email、網路銀行等帳號，也要更改密碼。
- 從中毒電腦存進手機的檔案，不要再傳到其他電腦打開。

如果訊息要你在手機上安裝 App、下載 APK 或輸入帳號密碼，那是另一種攻擊，手機一樣有危險。

## 使用方法

1. 用另一台乾淨的電腦，到 [Releases](../../releases/latest) 下載 `line-virus-killer.zip`。
2. 在 ZIP 上按右鍵，選「解壓縮全部」，再把整個資料夾用隨身碟複製到中毒電腦的桌面。
3. 雙擊 **`START.bat`**，出現「是否允許變更」時按「是」。
4. 輸入 `1` 檢查。
5. 如果出現紅色的 `[發現]`，先存好所有檔案，再輸入 `2`，並輸入大寫 `YES` 清除。
6. **保持斷網，立刻重新開機**，再檢查一次。

| 選項 | 用途 | 會變更電腦嗎 |
|---|---|---|
| 1 | 檢查有沒有中毒 | 不會 |
| 2 | 清除木馬 | 會，檔案會移到 `C:\Quarantine_IR_日期時間` |
| 3 | 產生詳細報告，給 IT 人員分析 | 只會新增報告資料夾 |

- 清除時可能藍屏或自動重開機。
- Windows 可能警告這是不明來源的檔案，因為這個工具沒有數位簽章。所有程式碼都是純文字，可以先用記事本查看。
- 隨身碟接過中毒電腦後，要先掃毒再使用。
- **詳細報告含有帳號、檔名和程式清單，請勿公開上傳，也不要貼到 Issues。**

## 清除後還要做什麼

1. 到「Windows 安全性 → 病毒與威脅防護 → 掃描選項」，執行 Microsoft Defender 離線掃描。
2. 用**另一台乾淨的電腦**更改 Email、LINE、網路銀行和公司系統的密碼，並登出所有裝置。
3. 刪除收到的 ZIP 檔，並清空資源回收筒。
4. 密碼都改完後，再重新登入電腦版 LINE。

「沒有找到」只代表沒有**這一版**木馬的特徵。木馬隨時可能更換檔名和位置，仍有異常時請找專業人員處理。

## 這個木馬怎麼運作

1. **騙你打開**：檔名偽裝成稅務或稽查公告，並要求用電腦查看。取得的樣本是 ZIP，裡面包著一個 `.img` 光碟映像檔。
2. **躲避防毒**：約 11 秒內植入隱藏檔，並把整個 `C:\ProgramData` 設為 Microsoft Defender 不掃描。
3. **確保開機就執行**：建立偽裝成 Google Chrome 的隱藏排程，之後再加上系統服務和登入啟動項目。
4. **躲進正常程式**：開機後出現一個來路異常的 `svchost.exe`，研判是木馬藏身的程序。
5. **散布給好友**：中毒後，受害者的 LINE 會大量發送訊息。LINE 程式本身沒有被竄改，研判是有人遠端操作。

## 工具會清除什麼

只有找到下列特徵才會動作：

- 指向木馬資料夾的排程和服務
- 登入啟動項目 `DVATARVXE43`
- 由工作排程器啟動的異常 `svchost.exe`
- 下方列出的木馬檔案
- 木馬加入的 Defender 排除項目

<details>
<summary><b>技術細節與入侵指標（給 IT 人員）</b></summary>

### 自動啟動

| 類型 | 名稱 | 內容 |
|---|---|---|
| 排程（隱藏、SYSTEM） | `\Microsoft\Windows\SharedPC\Google  Chrome App Help Viewer` | `P1MUS023051proc.exe` |
| 服務（LocalSystem） | `TSMgrSvc`（TinyServer Manager Service） | `TSMgrSvc.exe -r` |
| 使用者 Run 登錄值 | `DVATARVXE43` | `C:\Program Files (x86)\Microsoft OneNote\Pldilmn6p.exe` |

排程名稱的 `Google` 和 `Chrome` 之間有兩個空格。

### 檔案

位於 `C:\ProgramData\Microsoft OneDrive\setup\`：

| 檔案 | 簽章 | SHA-256 |
|---|---|---|
| `P1MUS023051proc.exe` | SignPath Foundation | `2F05F62E970CC03A5EFB97BAA7FE235724C741A1A2B692F5E0A3C09E206A82AD` |
| `TSMgrSvc.exe` | Shandong Anzai Information Technology | `5979E938EC2084CA35B5120A8712DD20578D80A3726FAD04137414EA4379D9CF` |
| `plugins\NSecRpter.exe` | NVIDIA | `935451EFDED98CB8E92852B87BB9A6CA240053BEC8BCB2CD847636A5F45D3D17` |
| `plugins\NvSmartMax64.dll` | 無 | `34EE1517748F547E977D6FCE9DFEE5C50CF319D81A5E1035E67523E713E9C3EE` |
| 誘餌 ZIP | 無 | `707AEEE6349C9C952B81008F6A5915E780BA8C8CDA34C8E77C4545E06E7AC22C` |

- 有效簽章不代表檔案安全，也不代表簽章公司與攻擊有關，正常程式也常被攻擊者拿來利用。
- `NSecRpter.exe` 可能是正常的 NVIDIA 程式，用來載入同資料夾的惡意 DLL。請連同所在位置一起判斷，不要只憑雜湊值封鎖。
- OneDrive 本身也會使用 `setup` 資料夾，資料夾存在不代表中毒。

### 分析範圍

- 只做靜態分析和系統蒐證，沒有執行樣本，也沒有解開 `.img`。
- 沒有取得遠端控制伺服器的位址，也沒有判定木馬家族。
- 誘餌 ZIP 是後來散布的版本，不是該次中毒最初打開的檔案。
- 沒有取得 `Pldilmn6p.exe` 的檔案，因此沒有雜湊值。

### 直接執行腳本

以系統管理員身分開啟 PowerShell：

```powershell
# 只檢查
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\remove.ps1

# 清除
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\remove.ps1 -Apply

# 產生詳細報告
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\collect.ps1
```

### 驗證狀況

- 最初版本在一台中毒的 Windows 11 電腦上完成清除，重開機後複查，已知項目沒有再出現。
- 公開版改為「找到特徵才動作」，以模擬資料和乾淨的 Windows 10 電腦測試，尚未在另一台中毒電腦上實測。

</details>

## 檔案說明

| 檔案 | 用途 |
|---|---|
| `START.bat` | 雙擊開啟選單 |
| `menu.ps1` | 選單 |
| `remove.ps1` | 檢查與清除 |
| `collect.ps1` | 產生詳細報告 |

這個工具不連網，也不會上傳任何資料。使用風險請自行評估，重要資料請先備份。
