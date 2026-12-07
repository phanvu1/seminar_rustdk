param([string]$Url)

if (-not $Url) { exit 0 }

try {
    $uri = [System.Uri]$Url
    $action = if ($uri.Host -eq 'file-transfer') { '--file-transfer' } else { '--connect' }

    $query = $uri.Query.TrimStart('?')
    $params = @{}
    foreach ($pair in ($query -split '&')) {
        if ($pair -match '^([^=]+)=(.*)$') {
            $k = [System.Uri]::UnescapeDataString($matches[1])
            $v = [System.Uri]::UnescapeDataString($matches[2])
            $params[$k] = $v
        }
    }

    $id = $params['id']
    if (-not $id) { exit 1 }

    $clientDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $exe = Join-Path $clientDir 'vynex.exe'
    if (-not (Test-Path $exe)) {
        $exe = Join-Path $clientDir 'rustdesk.exe'
    }
    if (-not (Test-Path $exe)) { exit 1 }

    $argsList = @($action, $id)
    if ($params['password']) {
        $argsList += @('--password', $params['password'])
    }
    if ($params['token']) {
        $argsList += @('--token', $params['token'])
    }
    if ($params['it_user']) {
        $argsList += @('--it-user', $params['it_user'])
    }

    Start-Process -FilePath $exe -ArgumentList $argsList -WorkingDirectory $clientDir
} catch {
    exit 1
}
