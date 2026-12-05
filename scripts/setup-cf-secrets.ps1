param([string]$EnvName = '')
$ErrorActionPreference = 'Stop'

Write-Host 'Asechka Cloudflare Workers Secret Setup' -ForegroundColor Cyan
Write-Host 'Secrets are sent directly from your machine to Cloudflare Workers via Wrangler.' -ForegroundColor DarkGray
Write-Host 'Tip: DATA_ENCRYPTION_KEY separates Camera/Vault/DO encryption from SESSION_SECRET so you can rotate SESSION_SECRET safely.' -ForegroundColor Yellow
Write-Host ''

$envArgs = @()
if ($EnvName) { $envArgs = @('--env', $EnvName) }

$specs = @(
  @{ Name = 'SITE_PASSWORD'; Prompt = 'SITE_PASSWORD (shared couple door password)' },
  @{ Name = 'SITE_PASSWORD_ASNAT'; Prompt = 'SITE_PASSWORD_ASNAT (optional dedicated Asnat password; Enter to skip)' },
  @{ Name = 'SITE_PASSWORD_YOUSSEF'; Prompt = 'SITE_PASSWORD_YOUSSEF (optional dedicated Youssef password; Enter to skip)' },
  @{ Name = 'SESSION_SECRET'; Prompt = 'SESSION_SECRET (32+ chars; Enter to keep/generate)' },
  @{ Name = 'DATA_ENCRYPTION_KEY'; Prompt = 'DATA_ENCRYPTION_KEY (32+ chars dedicated data key; Enter to skip & keep SESSION_SECRET)' },
  @{ Name = 'GEMINI_API_KEY'; Prompt = 'GEMINI_API_KEY (free Google AI Studio key for Love Translator & Hangman hints)' },
  @{ Name = 'VAPID_PUBLIC_KEY'; Prompt = 'VAPID_PUBLIC_KEY (from node scripts/generate-vapid.mjs; Enter to skip)' },
  @{ Name = 'VAPID_PRIVATE_KEY'; Prompt = 'VAPID_PRIVATE_KEY (from node scripts/generate-vapid.mjs; Enter to skip)' },
  @{ Name = 'VAPID_SUBJECT'; Prompt = 'VAPID_SUBJECT (e.g. mailto:love@asechka.app; Enter to skip)' }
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
  $val | npx wrangler secret put $item.Name @envArgs
  if ($LASTEXITCODE -ne 0) { throw "Failed setting $($item.Name)" }
}

Write-Host ''
Write-Host 'Configured Cloudflare Worker secrets:' -ForegroundColor Green
npx wrangler secret list @envArgs
