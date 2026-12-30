# 選單，由 START.bat 以系統管理員身分開啟
$Host.UI.RawUI.WindowTitle = 'LINE 木馬檢查與清除工具'
while ($true) {
    Write-Host "`n===== LINE 木馬檢查與清除工具 =====" -ForegroundColor Cyan
    Write-Host '  1. 檢查有沒有中毒（不會變更電腦）'
    Write-Host '  2. 清除木馬（先斷網、先存檔）'
    Write-Host '  3. 產生詳細報告，給 IT 人員分析（約 2～10 分鐘）'
    Write-Host '  Q. 離開'
    $choice = Read-Host '請輸入 1、2、3 或 Q，再按 Enter'
    try {
        switch ($choice.Trim().ToUpper()) {
            '1' { & "$PSScriptRoot\remove.ps1" }
            '2' {
                Write-Host '請先拔掉網路線或關閉 Wi-Fi，並存好所有檔案。清除時電腦可能藍屏或重開機。' -ForegroundColor Yellow
                if ((Read-Host '確定要清除請輸入 YES') -ceq 'YES') { & "$PSScriptRoot\remove.ps1" -Apply } else { Write-Host '已取消，沒有變更任何東西。' }
            }
            '3' { & "$PSScriptRoot\collect.ps1"; Write-Host '報告含帳號、檔名等個人資料，請勿公開上傳。' -ForegroundColor Yellow }
            'Q' { return }
            default { Write-Host '請輸入 1、2、3 或 Q。' }
        }
    } catch { Write-Host "發生錯誤：$_" -ForegroundColor Red }
}
