# Cria a chave de assinatura definitiva do SysMec para Android.
# Uso: powershell -ExecutionPolicy Bypass -File tool\criar_chave.ps1
# A chave e a senha ficam fora do projeto e nunca vão para o GitHub.
param(
    [string]$Pasta = (Join-Path $env:USERPROFILE 'sysmec_chave'),
    [securestring]$Senha
)
$ErrorActionPreference = 'Stop'

function ConvertTo-Texto([securestring]$valor) {
    (New-Object System.Net.NetworkCredential('', $valor)).Password
}

$chave = Join-Path $Pasta 'sysmec.jks'
$dados = Join-Path $Pasta 'chave.properties'
if ((Test-Path $chave) -or (Test-Path $dados)) {
    Write-Host "Já existe uma chave em $Pasta. Nada foi alterado."
    exit 1
}

$keytool = @(
    "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe",
    "$env:JAVA_HOME\bin\keytool.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $keytool) {
    Write-Host 'Não achei o keytool. Instale o Android Studio e tente de novo.'
    exit 1
}

if ($Senha) {
    $texto = ConvertTo-Texto $Senha
} else {
    Write-Host 'Crie a senha da chave: 12 ou mais letras e números, sem espaço, acento ou símbolo.'
    $texto = ConvertTo-Texto (Read-Host 'Senha' -AsSecureString)
    if ($texto -cne (ConvertTo-Texto (Read-Host 'Repita a senha' -AsSecureString))) {
        Write-Host 'As senhas são diferentes. Rode o comando de novo.'
        exit 1
    }
}
if ($texto -cnotmatch '^[A-Za-z0-9]{12,}$') {
    Write-Host 'Senha recusada: use 12 ou mais letras e números, sem espaço, acento ou símbolo.'
    exit 1
}

New-Item -ItemType Directory -Force $Pasta | Out-Null
$env:SYSMEC_SENHA = $texto
try {
    # O keytool escreve avisos na saída de erro; o que vale é o código de saída.
    $ErrorActionPreference = 'Continue'
    & $keytool -genkeypair -keystore $chave -storetype PKCS12 -alias sysmec `
        -keyalg RSA -keysize 4096 -validity 10000 -dname 'CN=SysMec' `
        -storepass:env SYSMEC_SENHA -keypass:env SYSMEC_SENHA
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($codigo -ne 0 -or -not (Test-Path $chave)) {
        Write-Host 'Não foi possível criar a chave.'
        exit 1
    }
    [IO.File]::WriteAllText($dados, "senha=$texto`n")
} finally {
    Remove-Item Env:SYSMEC_SENHA -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "Chave criada em $Pasta"
Write-Host 'Agora copie essa pasta inteira para um lugar seguro fora deste computador.'
Write-Host 'Ela contém a chave e a senha: não envie a ninguém nem junto com o app.'
