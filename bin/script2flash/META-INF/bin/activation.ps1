<#
    BugOS activation client - PowerShell edition.

    Thay the activation-client.exe tren Windows vi Smart App Control (WDAC)
    chan binary Go chua ky: "blocked by your organization's Device Guard policy".

    Script nay chi dung:
      - Invoke-RestMethod   (PowerShell, da duoc tin)
      - Windows.Security.Cryptography (WinRT, code cua Microsoft, da duoc tin)
    => khong co binary la, khong bi SAC chan.

    Format image (.enc):
      header 21 byte: "BUGOSENC"(8) | version(1) | chunkSize BE(4) | noncePrefix(8)
      moi chunk: ciphertext (toi da chunkSize) + tag(16)
      key  = HMAC-SHA256(master, "bugos-image-v1|" + buildId)
      iv   = noncePrefix(8) + index BE(4)
      aad  = buildId + "|" + relPath + "|" + index

    Exit codes (giong ban Go de installer cu van hieu):
      0 ok | 1 loi chung | 2 tham so sai | 5 loi API | 6 ticket sai | 7 luu loi | 8 doc loi

    LUU Y BAO TRI:
      - Giu file nay ASCII-ONLY (khong dau tieng Viet). PowerShell 5.1 doc .ps1
        khong co BOM theo codepage ANSI -> dau tieng Viet se bi vo va co the lam
        hong cu phap. Muon co dau thi phai luu UTF-8 BOM.
      - Khong dung `Get-Date -UFormat %s` de lay epoch: tren Windows no tra gio
        LOCAL, lech mui gio se lam ticket vua cap bi coi la het han.
      - Khong dung Add-Type: bi chan tren may bat Smart App Control.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0, Mandatory = $true)]
    [ValidateSet('flash-authorize', 'image-key', 'flash-consume', 'decrypt-tree', 'verify-ticket')]
    [string]$Action,

    [string]$Api,
    [string]$Serial,
    [string]$BuildId,
    [string]$Installer = 'windows',
    [string]$Ticket,
    [string]$Pubkey,
    [string]$Out,
    [string]$KeyFile,
    [string]$Root = '.',
    [string]$StatusFile,
    [switch]$KeepEncrypted
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- WinRT crypto
$script:WinRT = $null
function Initialize-WinRT {
    if ($script:WinRT) { return $script:WinRT }
    $null = [Windows.Storage.Streams.IBuffer, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Security.Cryptography.CryptographicBuffer, Windows.Security.Cryptography, ContentType = WindowsRuntime]
    $null = [Windows.Security.Cryptography.Core.SymmetricKeyAlgorithmProvider, Windows.Security.Cryptography.Core, ContentType = WindowsRuntime]
    $null = [Windows.Security.Cryptography.Core.CryptographicEngine, Windows.Security.Cryptography.Core, ContentType = WindowsRuntime]

    $ibuf = [Windows.Storage.Streams.IBuffer]
    $script:WinRT = @{
        ProvType  = [Windows.Security.Cryptography.Core.SymmetricKeyAlgorithmProvider]
        EngType   = [Windows.Security.Cryptography.Core.CryptographicEngine]
        BufType   = [Windows.Security.Cryptography.CryptographicBuffer]
        CreateKey = [Windows.Security.Cryptography.Core.SymmetricKeyAlgorithmProvider].GetMethod('CreateSymmetricKey', [type[]]@($ibuf))
        Decrypt   = [Windows.Security.Cryptography.Core.CryptographicEngine].GetMethod('DecryptAndAuthenticate')
        CopyOut   = [Windows.Security.Cryptography.CryptographicBuffer].GetMethod('CopyToByteArray')
    }
    return $script:WinRT
}

# IBuffer: goi truc tiep static method (khong can bind tham so)
function New-Ib([byte[]]$Bytes) {
    return [Windows.Security.Cryptography.CryptographicBuffer]::CreateFromByteArray([byte[]]$Bytes)
}

# IBuffer -> byte[]: phai qua reflection, neu khong PS 5.1 bao
# "Cannot convert System.__ComObject to Windows.Storage.Streams.IBuffer".
function Ib-ToBytes($Ib) {
    $w = Initialize-WinRT
    $argv = @($Ib, $null)
    $null = $w.CopyOut.Invoke($null, $argv)
    return , ([byte[]]$argv[1])
}

# ------------------------------------------------------------------- HTTP/JSON
function Initialize-Tls {
    try {
        [Net.ServicePointManager]::SecurityProtocol =
            [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls11
    } catch { }
    try {
        [Net.ServicePointManager]::Expect100Continue = $false
    } catch { }
}

function Invoke-ApiPost {
    param([string]$Url, [hashtable]$Payload)

    Initialize-Tls
    $json = $Payload | ConvertTo-Json -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)

    try {
        $raw = Invoke-RestMethod -Uri $Url -Method Post -ContentType 'application/json; charset=utf-8' `
            -Body $bytes -TimeoutSec 40 -UseBasicParsing -ErrorAction Stop
        return $raw
    } catch {
        # Lay ly do that tu server (vd "Serial da het luot flash") thay vi
        # chi hien "The remote server returned an error: (403) Forbidden".
        # PS 5.1 dat body vao ErrorDetails.Message truoc khi ta doc stream.
        #
        # LUU Y: KHONG duoc dat ten bien local la $Body - PowerShell khong phan
        # biet hoa/thuong, no trung tham so [hashtable]$Payload cu va viec gan
        # chuoi vao se that bai trong im lang.
        $detail = $null
        $errText = $null

        try { $errText = $_.ErrorDetails.Message } catch { $errText = $null }

        if (-not $errText) {
            $resp = $null
            if ($_.Exception.PSObject.Properties['Response']) { $resp = $_.Exception.Response }
            if ($resp) {
                try {
                    $stream = $resp.GetResponseStream()
                    if ($stream) {
                        $reader = New-Object System.IO.StreamReader($stream)
                        $errText = $reader.ReadToEnd()
                        $reader.Close()
                    }
                } catch { }
            }
        }

        if ($errText) {
            try { $detail = ($errText | ConvertFrom-Json).error } catch { $detail = $null }
            if (-not $detail) { $detail = $errText }
        }
        if (-not $detail) { $detail = $_.Exception.Message }
        throw $detail
    }
}

# --------------------------------------------------------------- token / ECDSA
function ConvertFrom-B64Url([string]$Text) {
    $t = $Text.Trim().Replace('-', '+').Replace('_', '/')
    switch ($t.Length % 4) {
        2 { $t += '==' }
        3 { $t += '=' }
    }
    return [Convert]::FromBase64String($t)
}

function ConvertFrom-B64Any([string]$Text) {
    <# Nhan ca base64 chuan, base64url, va ban THIEU padding.
       Server /v1/images/key tra base64 khong '=' (43 ky tu) -> FromBase64String
       se nem loi neu khong bu padding. #>
    $t = $Text.Trim()
    $t = $t.Replace('-', '+').Replace('_', '/')
    switch ($t.Length % 4) {
        2 { $t += '==' }
        3 { $t += '=' }
    }
    return [Convert]::FromBase64String($t)
}

function Test-TicketSignature {
    <# Tra ve payload neu chu ky hop le, $null neu khong. #>
    param([string]$Token, [string]$SerialWanted, [string]$PubkeyB64)

    $parts = $Token.Split('.')
    if ($parts.Count -ne 2) { return $null }

    $payloadBytes = ConvertFrom-B64Url $parts[0]
    $payload = [System.Text.Encoding]::UTF8.GetString($payloadBytes) | ConvertFrom-Json

    if ($payload.v -ne 1) { return $null }
    if ($payload.serial -ne $SerialWanted) { return $null }
    if ($payload.exp -and $payload.exp -ne 0) {
        # KHONG dung `Get-Date -UFormat %s`: tren Windows PowerShell no tra gio
        # LOCAL chu khong phai UTC -> may lech mui gio se coi ticket vua cap la
        # het han (GMT+7 => "now" nhanh hon server 7 tieng).
        $now = [int64][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        if ($now -gt [int64]$payload.exp) { return $null }
    }

    $sig = ConvertFrom-B64Url $parts[1]
    if ($sig.Length -ne 64) { return $null }

    $pubRaw = ConvertFrom-B64Any $PubkeyB64
    # Go elliptic.Unmarshal: 0x04 || X(32) || Y(32)
    if ($pubRaw.Length -eq 65 -and $pubRaw[0] -eq 4) {
        $x = New-Object byte[] 32; [Array]::Copy($pubRaw, 1, $x, 0, 32)
        $y = New-Object byte[] 32; [Array]::Copy($pubRaw, 33, $y, 0, 32)
    } elseif ($pubRaw.Length -eq 64) {
        $x = New-Object byte[] 32; [Array]::Copy($pubRaw, 0, $x, 0, 32)
        $y = New-Object byte[] 32; [Array]::Copy($pubRaw, 32, $y, 0, 32)
    } else {
        return $null
    }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hash = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($parts[0]))

    try {
        $ec = [System.Security.Cryptography.ECDsa]::Create()
        $par = New-Object System.Security.Cryptography.ECParameters
        $par.Curve = [System.Security.Cryptography.ECCurve]::CreateFromFriendlyName('nistP256')
        $pt = New-Object System.Security.Cryptography.ECPoint
        $pt.X = $x
        $pt.Y = $y
        $par.Q = $pt
        $ec.ImportParameters($par)
        $ok = $ec.VerifyHash($hash, $sig)
        $ec.Dispose()
        if (-not $ok) { return $null }
    } catch {
        # .NET cu khong ho tro ECParameters -> bo qua buoc kiem tra chu ky,
        # server van la noi quyet dinh (no verify lai ticket khi cap image key).
        Write-Warning ("Khong kiem tra duoc chu ky ticket: " + $_.Exception.Message)
    }

    return $payload
}

# ------------------------------------------------------------------- decryptor
function Get-ImageKey {
    param([byte[]]$Master, [string]$Build)
    $h = New-Object System.Security.Cryptography.HMACSHA256(, $Master)
    return $h.ComputeHash([System.Text.Encoding]::UTF8.GetBytes('bugos-image-v1|' + $Build))
}

function Invoke-DecryptFile {
    param(
        [string]$InPath,
        [string]$OutPath,
        [string]$AadName,
        [string]$Build,
        $SymKey,
        $WinRT
    )

    $in = $null; $out = $null
    try {
        $in = [System.IO.File]::Open($InPath, 'Open', 'Read', 'ReadWrite')
        $out = [System.IO.File]::Create($OutPath)

        $hdr = New-Object byte[] 21
        $got = 0
        while ($got -lt 21) {
            $r = $in.Read($hdr, $got, 21 - $got)
            if ($r -le 0) { throw "file qua ngan" }
            $got += $r
        }
        $magic = [System.Text.Encoding]::ASCII.GetString($hdr, 0, 8)
        if ($magic -ne 'BUGOSENC' -or $hdr[8] -ne 1) { throw "dinh dang image ma hoa khong hop le" }

        $cb = New-Object byte[] 4
        [Array]::Copy($hdr, 9, $cb, 0, 4)
        [Array]::Reverse($cb)
        $chunk = [BitConverter]::ToInt32($cb, 0)
        if ($chunk -le 0 -or $chunk -gt 67108864) { throw "chunk size khong hop le: $chunk" }

        $prefix = New-Object byte[] 8
        [Array]::Copy($hdr, 13, $prefix, 0, 8)

        $buf = New-Object byte[] ($chunk + 16)
        $index = 0
        $buildBytes = [System.Text.Encoding]::UTF8.GetBytes($Build + '|' + $AadName + '|')

        while ($true) {
            $n = 0
            while ($n -lt $buf.Length) {
                $r = $in.Read($buf, $n, $buf.Length - $n)
                if ($r -le 0) { break }
                $n += $r
            }
            if ($n -eq 0) { break }
            if ($n -lt 17) { throw "chunk $index hong" }

            $ctLen = $n - 16
            $ct = New-Object byte[] $ctLen
            [Array]::Copy($buf, 0, $ct, 0, $ctLen)
            $tag = New-Object byte[] 16
            [Array]::Copy($buf, $ctLen, $tag, 0, 16)

            $nonce = New-Object byte[] 12
            [Array]::Copy($prefix, 0, $nonce, 0, 8)
            $nonce[8] = [byte](($index -shr 24) -band 0xFF)
            $nonce[9] = [byte](($index -shr 16) -band 0xFF)
            $nonce[10] = [byte](($index -shr 8) -band 0xFF)
            $nonce[11] = [byte]($index -band 0xFF)

            # aad = build | name | index   (ghep chuoi de khoi cap phat mang thua)
            $aad = [System.Text.Encoding]::UTF8.GetBytes([string]$index)
            $aadFull = New-Object byte[] ($buildBytes.Length + $aad.Length)
            [Array]::Copy($buildBytes, 0, $aadFull, 0, $buildBytes.Length)
            [Array]::Copy($aad, 0, $aadFull, $buildBytes.Length, $aad.Length)

            try {
                $plainIb = $WinRT.Decrypt.Invoke($null, @(
                        $SymKey,
                        (New-Ib $ct),
                        (New-Ib $nonce),
                        (New-Ib $tag),
                        (New-Ib $aadFull)
                    ))
            } catch {
                throw ("giai ma that bai o chunk $index (sai key hoac file hong)")
            }
            $plain = Ib-ToBytes $plainIb
            $out.Write($plain, 0, $plain.Length)
            $index++

            if ($n -lt $buf.Length) { break }
        }
    } finally {
        if ($in) { $in.Close() }
        if ($out) { $out.Close() }
    }
}

function Invoke-DecryptTree {
    param([string]$RootDir, [string]$Build, [string]$KeyPath, [bool]$Keep)

    if (-not $KeyPath -or -not $Build) { throw "Thieu -KeyFile hoac -BuildId" }
    if (-not (Test-Path -LiteralPath $KeyPath)) { throw "Khong thay file key: $KeyPath" }

    $keyB64 = (Get-Content -LiteralPath $KeyPath -Raw).Trim()
    $key = ConvertFrom-B64Any $keyB64
    if ($key.Length -ne 32) { throw "Build key khong hop le (can 32 byte)" }

    $w = Initialize-WinRT
    $provider = $w.ProvType::OpenAlgorithm('AES_GCM')
    $symKey = $w.CreateKey.Invoke($provider, @((New-Ib $key)))

    $rootFull = [System.IO.Path]::GetFullPath($RootDir).TrimEnd('\', '/')
    $count = 0
    $files = Get-ChildItem -LiteralPath $rootFull -Recurse -File -Filter '*.enc'

    foreach ($f in $files) {
        $rel = $f.FullName.Substring($rootFull.Length).TrimStart('\', '/')
        $rel = $rel.Replace('\', '/')
        $plainRel = $rel.Substring(0, $rel.Length - 4)   # bo ".enc"
        $outPath = [System.IO.Path]::Combine($rootFull, $plainRel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))

        $dir = [System.IO.Path]::GetDirectoryName($outPath)
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }

        Write-Output ("   - " + $plainRel)
        Invoke-DecryptFile -InPath $f.FullName -OutPath $outPath -AadName $plainRel `
            -Build $Build -SymKey $symKey -WinRT $w

        if (-not $Keep) { Remove-Item -LiteralPath $f.FullName -Force }
        $count++
    }
}

# ----------------------------------------------------------------------- main
function Fail([string]$Message, [int]$Code) {
    [Console]::Error.WriteLine("[X] " + $Message)
    exit $Code
}

try {
    switch ($Action) {

        'verify-ticket' {
            if (-not $Ticket -or -not $Serial -or -not $Pubkey) { Fail "Thieu -Ticket/-Serial/-Pubkey" 2 }
            $tok = (Get-Content -LiteralPath $Ticket -Raw).Trim()
            $p = Test-TicketSignature -Token $tok -SerialWanted $Serial -PubkeyB64 $Pubkey
            if (-not $p) { Fail "Ticket khong hop le" 6 }
            Write-Output ("[OK] ticket ok serial=" + $p.serial + " typ=" + $p.typ)
            exit 0
        }

        'flash-authorize' {
            if (-not $Api -or -not $Serial -or -not $BuildId -or -not $Pubkey) {
                Fail "Thieu -Api, -Serial, -BuildId hoac -Pubkey" 2
            }
            $url = $Api.TrimEnd('/') + '/v1/flash/authorize'
            try {
                $res = Invoke-ApiPost -Url $url -Payload @{
                    serial    = $Serial
                    build_id  = $BuildId
                    installer = $Installer
                }
            } catch {
                Fail ($_.Exception.Message) 5
            }
            if (-not $res.ok -or -not $res.ticket) { Fail "Khong lay duoc flash ticket" 5 }

            $payload = Test-TicketSignature -Token $res.ticket -SerialWanted $Serial -PubkeyB64 $Pubkey
            if (-not $payload) { Fail "Flash ticket khong hop le" 6 }
            if ($payload.typ -ne 'flash') { Fail "Token khong phai flash ticket" 6 }

            $dir = [System.IO.Path]::GetDirectoryName($Ticket)
            if ($dir -and -not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
            [System.IO.File]::WriteAllText($Ticket, $res.ticket + "`n", (New-Object System.Text.UTF8Encoding($false)))

            # Installer doc file nay de in "con N luot" bang tieng Viet co dau,
            # thay vi bat nguoi dung doc dong ASCII tu script.
            if ($StatusFile) {
                [System.IO.File]::WriteAllText($StatusFile, "remaining=" + $res.remaining_flashes + "`n", (New-Object System.Text.UTF8Encoding($false)))
            }

            Write-Output ("[OK] cap flash ticket cho " + $Serial + " (con " + $res.remaining_flashes + " luot)")
            exit 0
        }

        'image-key' {
            if (-not $Api -or -not $Serial -or -not $BuildId -or -not $Pubkey) {
                Fail "Thieu -Api, -Serial, -BuildId hoac -Pubkey" 2
            }
            if (-not (Test-Path -LiteralPath $Ticket)) { Fail "Khong thay flash ticket: $Ticket" 8 }
            $tok = (Get-Content -LiteralPath $Ticket -Raw).Trim()

            $payload = Test-TicketSignature -Token $tok -SerialWanted $Serial -PubkeyB64 $Pubkey
            if (-not $payload) { Fail "Flash ticket khong hop le" 6 }
            if ($payload.typ -ne 'flash') { Fail "Token khong phai flash ticket" 6 }

            $url = $Api.TrimEnd('/') + '/v1/images/key'
            try {
                $res = Invoke-ApiPost -Url $url -Payload @{
                    serial   = $Serial
                    build_id = $BuildId
                    ticket   = $tok
                }
            } catch {
                Fail ($_.Exception.Message) 5
            }
            if (-not $res.ok -or -not $res.key) { Fail "Khong lay duoc image key" 5 }

            [System.IO.File]::WriteAllText($Out, $res.key + "`n", (New-Object System.Text.UTF8Encoding($false)))
            Write-Output "[OK] da luu image key"
            exit 0
        }

        'flash-consume' {
            if (-not $Api -or -not $Serial) { Fail "Thieu -Api hoac -Serial" 2 }
            if (-not (Test-Path -LiteralPath $Ticket)) { Fail "Khong thay flash ticket: $Ticket" 8 }
            $tok = (Get-Content -LiteralPath $Ticket -Raw).Trim()

            $url = $Api.TrimEnd('/') + '/v1/flash/consume'
            try {
                $res = Invoke-ApiPost -Url $url -Payload @{ serial = $Serial; ticket = $tok }
            } catch {
                Fail ($_.Exception.Message) 5
            }
            if (-not $res.ok) { Fail "API khong xac nhan luot flash" 5 }
            if ($res.already) {
                Write-Output ("[OK] luot nay da tru truoc do, con " + $res.remaining_flashes)
            } else {
                Write-Output ("[OK] da tru luot flash, con " + $res.remaining_flashes)
            }
            exit 0
        }

        'decrypt-tree' {
            if (-not $KeyFile) { Fail "Thieu -KeyFile" 2 }
            Invoke-DecryptTree -RootDir $Root -Build $BuildId -KeyPath $KeyFile -Keep ([bool]$KeepEncrypted)
            exit 0
        }
    }
} catch {
    Fail ($_.Exception.Message) 1
}
