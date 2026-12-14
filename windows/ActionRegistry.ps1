# Trusted built-in catalog. No discovery, external script loading or arbitrary commands.
$tasks = @(
    [pscustomobject]@{ Id='system.overview'; Module='system'; Title='Система и память'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-System } }
    [pscustomobject]@{ Id='system.disks'; Module='system'; Title='Свободное место на дисках'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-Disks } }
    [pscustomobject]@{ Id='system.processes'; Module='system'; Title='Топ процессов по памяти'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-Processes } }
    [pscustomobject]@{ Id='system.apps'; Module='system'; Title='Память по приложениям'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-ProcessesByApp } }
    [pscustomobject]@{ Id='network.routes'; Module='network'; Title='Сеть и маршруты'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-Network } }
    [pscustomobject]@{ Id='network.vpn'; Module='network'; Title='AmneziaWG / Zapret / WinDivert'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-Vpn } }
    [pscustomobject]@{ Id='network.connectivity'; Module='network'; Title='DNS и доступность интернета'; Capability='ExternalNetwork'; RequiresFolder=$false; Run={ Read-NetworkDiagnostics } }
    [pscustomobject]@{ Id='files.overview'; Module='files'; Title='Крупные файлы в папке'; Capability='Folder'; RequiresFolder=$true; Run={ Read-Folder } }
    [pscustomobject]@{ Id='files.sort'; Module='files'; Title='План сортировки папки'; Capability='Folder'; RequiresFolder=$true; Run={ Read-SortPlan } }
    [pscustomobject]@{ Id='files.duplicates'; Module='files'; Title='Поиск дубликатов SHA-256'; Capability='FileContent'; RequiresFolder=$true; Run={ Read-Duplicates } }
    [pscustomobject]@{ Id='system.events'; Module='events'; Title='Сбои и события Windows'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-FlowEvents } }
    [pscustomobject]@{ Id='hardware.inventory'; Module='hardware'; Title='Паспорт оборудования'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-FlowHardware } }
    [pscustomobject]@{ Id='security.startup'; Module='security'; Title='Автозапуск и программы'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-FlowStartupAudit } }
    [pscustomobject]@{ Id='security.processes'; Module='security'; Title='Подозрительные процессы'; Capability='FileContent'; RequiresFolder=$false; Run={ Read-FlowSuspiciousProcesses } }
    [pscustomobject]@{ Id='network.sockets'; Module='network'; Title='Соединения, порты и IPv6'; Capability='LocalRead'; RequiresFolder=$false; Run={ Read-FlowNetworkInventory } }
)
$flowPresets = @(
    [pscustomobject]@{ Title='Снимок компьютера'; Steps=@('system.overview','system.disks','system.processes','system.apps') }
    [pscustomobject]@{ Title='Проблемы с VPN / сетью'; Steps=@('network.routes','network.vpn','network.connectivity','network.sockets') }
    [pscustomobject]@{ Title='Разбор загрузок'; Steps=@('files.overview','files.sort','files.duplicates') }
    [pscustomobject]@{ Title='Полная диагностика'; Steps=@('system.overview','system.disks','system.processes','system.apps','network.routes','network.vpn','network.connectivity','files.overview','files.sort','files.duplicates','system.events','hardware.inventory','security.startup','security.processes','network.sockets') }
    [pscustomobject]@{ Title='Сбои Windows'; Steps=@('system.events') }
    [pscustomobject]@{ Title='Оборудование'; Steps=@('hardware.inventory') }
    [pscustomobject]@{ Title='Безопасность'; Steps=@('security.startup','security.processes','network.sockets') }
)
