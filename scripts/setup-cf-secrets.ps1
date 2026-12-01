$ErrorActionPreference = 'Stop'

Write-Host 'Asechka Cloudflare Workers Secret Setup' -ForegroundColor Cyan
Write-Host 'Secrets are sent directly from your machine to Cloudflare Workers via Wrangler.' -ForegroundColor DarkGray
Write-Host 'Note: Keep your original SESSION_SECRET if you want to decrypt existing camera rolls and Time Vaults.' -ForegroundColor Yellow
Write-Host ''

$specs = @(
  @{ Name = 'SITE_PASSWORD'; Prompt = 'SITE_PASSWORD (your shared couple door password)' },
  @{ Name = 'SESSION_SECRET'; Prompt = 'SESSION_SECRET (32+ chars; keep original for camera/vault, or press Enter to generate new)' },
  @{ Name = 'MUSIC_GITHUB_TOKEN'; Prompt = 'MUSIC_GITHUB_TOKEN (GitHub fine-grained token with Contents Read/Write on asechka-website)' },
  @{ Name = 'GEMINI_API_KEY'; Prompt = 'GEMINI_API_KEY (Google AI Studio Gemini key for Love Translator & Hangman AI hints)' }
)

foreach ($item in $specs) {
  $sec = Read-Host -Prompt $item.Prompt -AsSecureString
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
  try {
    $val = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
  } finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
  }
  if ([string]::IsNullOrWhiteSpace($val)) {
    if ($item.Name -eq 'SESSION_SECRET') {
      $bytes = New-Object byte[] 48
      [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
      $val = ($bytes | ForEach-Object { $_.ToString('x2') }) -join ''
      Write-Host 'Generated fresh 96-char hex SESSION_SECRET.' -ForegroundColor Yellow
    } else {
      Write-Host "Skipping $($item.Name) (blank)." -ForegroundColor DarkYellow
      continue
    }
  }
  $val | npx wrangler secret put $item.Name
  if ($LASTEXITCODE -ne 0) { throw "Failed setting $($item.Name)" }
}

Write-Host ''
Write-Host 'Configured Cloudflare Worker secrets:' -ForegroundColor Green
npx wrangler secret list
