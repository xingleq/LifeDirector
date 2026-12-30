#requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('Build','Initialize','Backup','Restore','Check')]
    [string]$Action = 'Build',
    [string]$Archive,
    [string]$Jdk = $env:JAVA_HOME
)
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This helper uses Windows user protection.' }
$folder = Join-Path $HOME '.lifedirector\signing'
$store = Join-Path $folder 'release.p12'
$secret = Join-Path $folder 'password.dpapi'
$keytool = Join-Path $Jdk 'bin\keytool.exe'
if (!(Test-Path -LiteralPath $keytool)) { throw 'Specify -Jdk with your JDK 17 directory.' }
if ($Action -in 'Backup','Restore') {
    if (!$Archive -or ![IO.Path]::IsPathFullyQualified($Archive)) { throw 'Specify an absolute -Archive path outside the project.' }
    $Archive = [IO.Path]::GetFullPath($Archive)
    if ([IO.Path]::GetExtension($Archive) -ne '.p12' -or
        $Archive.StartsWith((Split-Path $PSScriptRoot) + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Use a .p12 file outside the project.'
    }
    if ((Test-Path -LiteralPath $Archive) -ne ($Action -eq 'Restore')) { throw 'Missing source or destination already exists.' }
}
function Invoke-SigningTool {
    & $keytool @args
    if ($LASTEXITCODE) { throw 'Keytool operation failed.' }
}
function Get-SigningFingerprint([string]$Path,[securestring]$Password) {
    $cert = [Security.Cryptography.X509Certificates.X509Certificate2]::new(
        $Path, $Password, [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)
    try {
        if (!$cert.HasPrivateKey) { throw 'Missing private key.' }
        $cert.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256)
    } finally { $cert.Dispose() }
}
$oldJava = $env:JAVA_HOME
$oldPassword = $env:LD_SIGNING_PASSWORD
$oldStore = $env:LD_SIGNING_STORE
$oldPortablePassword = $env:LD_PORTABLE_PASSWORD
$expected = 'A1C59187476FF4BE4E0341C8B739CCDAF725452F6D0877B3B448E8D83579869B'
try {
    $env:JAVA_HOME = $Jdk
    if ($Action -in 'Initialize','Restore') {
        if (Test-Path -LiteralPath $folder) { throw 'Signing directory already exists. Never overwrite a release key.' }
        if ($Action -eq 'Restore') {
            $portable = Read-Host 'Portable key password' -AsSecureString
            if ((Get-SigningFingerprint $Archive $portable) -ne $expected) { throw 'Wrong certificate. No changes made.' }
            $env:LD_PORTABLE_PASSWORD = [Net.NetworkCredential]::new('', $portable).Password
        }
        $null = New-Item -ItemType Directory -Path $folder
        $acl = Get-Acl -LiteralPath $folder
        $acl.SetAccessRuleProtection($true,$false)
        $acl.SetAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.WindowsIdentity]::GetCurrent().User,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
        Set-Acl -LiteralPath $folder -AclObject $acl
        $env:LD_SIGNING_PASSWORD = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
        $secure = ConvertTo-SecureString $env:LD_SIGNING_PASSWORD -AsPlainText -Force
        ConvertFrom-SecureString $secure | Set-Content -LiteralPath $secret -Encoding ascii
        if ($Action -eq 'Initialize') {
            Invoke-SigningTool -genkeypair -alias lifedirector -keyalg RSA -keysize 4096 -sigalg SHA256withRSA -validity 18263 -dname 'CN=Life Director' -keystore $store -storetype PKCS12 '-storepass:env' LD_SIGNING_PASSWORD
        } else {
            Invoke-SigningTool -importkeystore -srckeystore $Archive -srcstoretype PKCS12 '-srcstorepass:env' LD_PORTABLE_PASSWORD -srcalias lifedirector -destkeystore $store -deststoretype PKCS12 '-deststorepass:env' LD_SIGNING_PASSWORD '-destkeypass:env' LD_SIGNING_PASSWORD
        }
    }
    $secure = Get-Content -LiteralPath $secret | ConvertTo-SecureString
    $fingerprint = Get-SigningFingerprint $store $secure
    Write-Host "SHA-256  $fingerprint"
    if ($Action -ne 'Initialize' -and $fingerprint -ne $expected) {
        throw 'Unexpected signing certificate. Check the original release key.'
    }
    $env:LD_SIGNING_PASSWORD = [Net.NetworkCredential]::new('', $secure).Password
    $env:LD_SIGNING_STORE = $store
    if ($Action -eq 'Backup') {
        $portable = Read-Host 'New portable password (at least 16 ASCII characters)' -AsSecureString
        $check = Read-Host 'Repeat the new password' -AsSecureString
        $env:LD_PORTABLE_PASSWORD = [Net.NetworkCredential]::new('', $portable).Password
        if ($env:LD_PORTABLE_PASSWORD -cnotmatch '^[!-~]{16,}$' -or
            $env:LD_PORTABLE_PASSWORD -cne [Net.NetworkCredential]::new('', $check).Password) {
            throw 'Use at least 16 matching printable ASCII characters without spaces.'
        }
        Invoke-SigningTool -importkeystore -srckeystore $store -srcstoretype PKCS12 '-srcstorepass:env' LD_SIGNING_PASSWORD -srcalias lifedirector -destkeystore $Archive -deststoretype PKCS12 '-deststorepass:env' LD_PORTABLE_PASSWORD '-destkeypass:env' LD_PORTABLE_PASSWORD
        if ((Get-SigningFingerprint $Archive $check) -ne $fingerprint) { throw 'Backup verification failed.' }
        Write-Host 'Portable signing key verified.'
    }
    if ($Action -eq 'Build') {
        Push-Location (Split-Path $PSScriptRoot)
        try {
            flutter --no-version-check --suppress-analytics build apk --release --no-pub
            if ($LASTEXITCODE) { throw 'APK build failed.' }
        } finally { Pop-Location }
    }
} finally {
    $env:LD_PORTABLE_PASSWORD = $oldPortablePassword
    $env:LD_SIGNING_PASSWORD = $oldPassword
    $env:LD_SIGNING_STORE = $oldStore
    $env:JAVA_HOME = $oldJava
}
