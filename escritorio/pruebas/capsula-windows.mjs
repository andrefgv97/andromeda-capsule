// Instala Windows 11 en una cápsula, en una computadora con Linux, sin que nadie toque nada: comprueba que el
// instalador de Microsoft acepta la máquina virtual (TPM 2.0, UEFI, procesador), que Windows llega al escritorio con
// red y sonido, y que se puede suspender y continuar. Usa la versión de evaluación de Windows 11 Enterprise.
//
//   node pruebas/capsula-windows.mjs <programa> <carpeta para capturas y registro> <iso de Windows>
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { abrir, capsula, correr, crear, cual, enTierra, esclusa, esperar, foto, hasta, lanzar, llega, p, paso, pedir, salida, segundos } from "./comun.mjs";

const iso = path.resolve(process.argv[4]);

await correr(async () => {
  await abrir();
  await pedir("fijarAjustes", { fondoAnimado: false });
  await paso("Crear una cápsula de Windows", () => crear("windows", { nombre: "Windows 11", discoGB: 64 }), true);
  const id = cual();

  await paso("Preparar las respuestas del instalador", async () => {
    // La dirección de la esclusa se conoce al despegar: se lanza un momento, vacía.
    await lanzar();
    const { direccionCarpetas } = await capsula();
    await pedir("abortar", id);
    await hasta("abortar", 20, enTierra);
    const respuestas = isoDeRespuestas(direccionCarpetas);
    const { config } = await capsula();
    await pedir("actualizar", { ...config, rutaISO: iso, rutaControladores: respuestas });
    return direccionCarpetas;
  }, true);

  await paso("Instalar Windows 11", async () => {
    await lanzar();
    const desde = Date.now();
    let siguiente = 5;
    const informe = await hasta("el escritorio de Windows", 5400, async () => {
      if (segundos(desde) >= siguiente) {
        await foto(`instalando-${String(siguiente).padStart(4, "0")}`);
        siguiente += siguiente < 60 ? 15 : siguiente < 300 ? 60 : 180;
      }
      const c = await capsula();
      if (c.estado === "tierra") throw new Error(`la cápsula aterrizó sola: ${c.aviso}`);
      const ruta = path.join(esclusa(), "informe.txt");
      return fs.existsSync(ruta) && fs.statSync(ruta).size > 0 && fs.readFileSync(ruta, "utf8");
    }, 2000);
    fs.writeFileSync(path.join(salida, "informe-de-windows.txt"), informe);
    await esperar(5000);
    await foto("escritorio");
    return `${Math.round(segundos(desde) / 60)} min`;
  }, true);

  const latido = () => {
    const ruta = path.join(esclusa(), "latido.txt");
    return fs.existsSync(ruta) ? fs.readFileSync(ruta, "utf8") : "";
  };
  await paso("Suspender y continuar Windows", async () => {
    await llega("latido.txt", 60);
    const desde = Date.now();
    await p.click('.mandos button:has-text("Suspender")');
    await hasta("suspender", 180, enTierra);
    const c = await capsula();
    if (!c.suspendida) throw new Error(`no quedó suspendida: ${c.aviso}`);
    const guardar = segundos(desde);
    await esperar(1500);
    const antes = latido();
    const otra = Date.now();
    await lanzar();
    const cargar = segundos(otra);
    await hasta("que Windows siga vivo", 60, () => latido() !== antes);
    await esperar(3000);
    await foto("continuada");
    return `guardar ${guardar} s, continuar ${cargar} s`;
  });

  await paso("Apagar Windows", async () => {
    const desde = Date.now();
    await p.click('.mandos button:has-text("Apagar")');
    await hasta("el apagado", 150, enTierra);
    const { aviso } = await capsula();
    if (aviso) throw new Error(aviso);
    return `${segundos(desde)} s`;
  });
});

/** Un CD con autounattend.xml: lo que una persona elegiría en el instalador, y un informe al llegar al escritorio. */
function isoDeRespuestas(direccion) {
  const carpeta = fs.mkdtempSync(path.join(os.tmpdir(), "respuestas-"));
  const dentro = path.join(carpeta, "cd");
  fs.mkdirSync(dentro);
  fs.writeFileSync(path.join(dentro, "informe.ps1"), `
$d = '${direccion}/Esclusa'
$ErrorActionPreference = 'Continue'
& {
  Get-CimInstance Win32_OperatingSystem | Format-List Caption, Version, BuildNumber
  Get-CimInstance Win32_ComputerSystem | Format-List Manufacturer, Model, NumberOfLogicalProcessors, TotalPhysicalMemory
  "Arranque seguro disponible: $(try { Confirm-SecureBootUEFI } catch { $_.Exception.Message })"
  Get-Tpm | Format-List TpmPresent, TpmReady, ManufacturerVersion
  Get-CimInstance Win32_VideoController | Format-List Name, CurrentHorizontalResolution, CurrentVerticalResolution
  Get-CimInstance Win32_SoundDevice | Format-List Name, Status
  Get-NetAdapter | Format-Table Name, InterfaceDescription, Status, LinkSpeed
  'Dispositivos con problemas:'; Get-PnpDevice | Where-Object Status -ne 'OK' | Where-Object Present | Format-Table Status, Class, FriendlyName, InstanceId
} *>&1 | Out-File -Encoding utf8 C:\\informe.txt
while ($true) {
  if (-not $listo) { curl.exe -s -T C:\\informe.txt "$d/"; $listo = $? }
  (Get-Date).Ticks | Out-File -Encoding ascii C:\\latido.txt; curl.exe -s -T C:\\latido.txt "$d/"; Start-Sleep 3
}
`);
  const comun = 'processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"';
  const idioma = "<InputLocale>en-US</InputLocale><SystemLocale>en-US</SystemLocale><UILanguage>en-US</UILanguage><UserLocale>en-US</UserLocale>";
  fs.writeFileSync(path.join(dentro, "autounattend.xml"), `<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="windowsPE">
    <component name="Microsoft-Windows-International-Core-WinPE" ${comun}><SetupUILanguage><UILanguage>en-US</UILanguage></SetupUILanguage>${idioma}</component>
    <component name="Microsoft-Windows-Setup" ${comun}>
      <DiskConfiguration><WillShowUI>OnError</WillShowUI><Disk wcm:action="add"><DiskID>0</DiskID><WillWipeDisk>true</WillWipeDisk>
        <CreatePartitions>
          <CreatePartition wcm:action="add"><Order>1</Order><Type>EFI</Type><Size>300</Size></CreatePartition>
          <CreatePartition wcm:action="add"><Order>2</Order><Type>MSR</Type><Size>16</Size></CreatePartition>
          <CreatePartition wcm:action="add"><Order>3</Order><Type>Primary</Type><Extend>true</Extend></CreatePartition>
        </CreatePartitions>
        <ModifyPartitions>
          <ModifyPartition wcm:action="add"><Order>1</Order><PartitionID>1</PartitionID><Format>FAT32</Format><Label>EFI</Label></ModifyPartition>
          <ModifyPartition wcm:action="add"><Order>2</Order><PartitionID>3</PartitionID><Format>NTFS</Format><Label>Windows</Label><Letter>C</Letter></ModifyPartition>
        </ModifyPartitions></Disk></DiskConfiguration>
      <ImageInstall><OSImage><InstallFrom><MetaData wcm:action="add"><Key>/IMAGE/INDEX</Key><Value>1</Value></MetaData></InstallFrom>
        <InstallTo><DiskID>0</DiskID><PartitionID>3</PartitionID></InstallTo></OSImage></ImageInstall>
      <UserData><AcceptEula>true</AcceptEula><FullName>Piloto</FullName><Organization>Andromeda</Organization></UserData>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" ${comun}>${idioma}</component>
    <component name="Microsoft-Windows-Shell-Setup" ${comun}>
      <OOBE><HideEULAPage>true</HideEULAPage><HideOnlineAccountScreens>true</HideOnlineAccountScreens><HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE><ProtectYourPC>3</ProtectYourPC></OOBE>
      <UserAccounts><LocalAccounts><LocalAccount wcm:action="add"><Name>Piloto</Name><Group>Administrators</Group><Password><Value>piloto</Value><PlainText>true</PlainText></Password></LocalAccount></LocalAccounts></UserAccounts>
      <AutoLogon><Enabled>true</Enabled><Username>Piloto</Username><LogonCount>5</LogonCount><Password><Value>piloto</Value><PlainText>true</PlainText></Password></AutoLogon>
      <FirstLogonCommands><SynchronousCommand wcm:action="add"><Order>1</Order>
        <CommandLine>cmd /c for %d in (D E F G) do if exist %d:\\informe.ps1 start "" powershell -ExecutionPolicy Bypass -File %d:\\informe.ps1</CommandLine></SynchronousCommand></FirstLogonCommands>
    </component>
  </settings>
</unattend>
`);
  const cd = path.join(carpeta, "respuestas.iso");
  execFileSync("xorriso", ["-as", "mkisofs", "-quiet", "-J", "-r", "-V", "RESPUESTAS", "-o", cd, dentro]);
  return cd;
}
