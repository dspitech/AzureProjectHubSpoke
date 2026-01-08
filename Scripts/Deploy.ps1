# 🛠️ Configuration Initiale


$RG = "RG-HUB-SPOKE-PROJECT"
$Loc = "norwayeast"
$AdminUser = "azure_admin"
$AdminPass = "Enterprise@Secure2025!"


################################# Étape 1 : Création du groupe de Ressources

Write-Host "--- Étape 1 : Création du Groupe de Ressources ---" -ForegroundColor Cyan
az group create --name $RG --location $Loc

####################### Étape 2 : Création des VNets et Subnets


Write-Host "--- Étape 2 : Création des VNets et Subnets ---" -ForegroundColor Cyan

# VNet Hub & Spokes
az network vnet create -g $RG -n "VnetHub" --address-prefix "10.0.0.0/16" --location $Loc
az network vnet create -g $RG -n "VnetSpoke1" --address-prefix "192.168.0.0/24" --location $Loc
az network vnet create -g $RG -n "VnetSpoke2" --address-prefix "172.16.0.0/24" --location $Loc

# Subnets Hub (Firewall, Bastion, Prod)
az network vnet subnet create -g $RG --vnet-name "VnetHub" -n "AzureFirewallSubnet" --address-prefix "10.0.2.0/24"
az network vnet subnet create -g $RG --vnet-name "VnetHub" -n "AzureBastionSubnet" --address-prefix "10.0.4.0/24"
az network vnet subnet create -g $RG --vnet-name "VnetHub" -n "Prod" --address-prefix "10.0.1.0/24"

# Subnets Spokes
az network vnet subnet create -g $RG --vnet-name "VnetSpoke1" -n "Prod" --address-prefix "192.168.0.0/24"
az network vnet subnet create -g $RG --vnet-name "VnetSpoke2" -n "Prod" --address-prefix "172.16.0.0/24"

################ Étape 3 : Network Security Groups (NSG) & Règles ICMP


Write-Host "--- Étape 3 : Configuration des NSG ---" -ForegroundColor Cyan

az network nsg create -g $RG -n "NSG-Spoke1" --location $Loc
az network nsg create -g $RG -n "NSG-Spoke2" --location $Loc

# Règle Inbound pour autoriser le Ping
az network nsg rule create -g $RG --nsg-name "NSG-Spoke1" -n "Allow-Ping-Inbound" --priority 100 --access Allow --protocol Icmp --direction Inbound --source-address-prefixes "*" --destination-address-prefixes "*"
az network nsg rule create -g $RG --nsg-name "NSG-Spoke2" -n "Allow-Ping-Inbound" --priority 100 --access Allow --protocol Icmp --direction Inbound --source-address-prefixes "*" --destination-address-prefixes "*"

# Association
az network vnet subnet update -g $RG --vnet-name "VnetSpoke1" -n "Prod" --network-security-group "NSG-Spoke1"
az network vnet subnet update -g $RG --vnet-name "VnetSpoke2" -n "Prod" --network-security-group "NSG-Spoke2"

################################## Étape 4 : Machines Virtuelles (VMs)


Write-Host "--- Étape 4 : Création des VMs ---" -ForegroundColor Cyan

az vm create -g $RG -n "VM-SPOKE-1" --image "MicrosoftWindowsServer:WindowsServer:2022-Datacenter-g2:latest" --size "Standard_B2s" --admin-username $AdminUser --admin-password $AdminPass --vnet-name "VnetSpoke1" --subnet "Prod" --public-ip-address "" --nsg "NSG-Spoke1"

az vm create -g $RG -n "VM-SPOKE-2" --image "MicrosoftWindowsServer:WindowsServer:2022-Datacenter-g2:latest" --size "Standard_B2s" --admin-username $AdminUser --admin-password $AdminPass --vnet-name "VnetSpoke2" --subnet "Prod" --public-ip-address "" --nsg "NSG-Spoke2"

######################################## Étape 5 : Azure Firewall


Write-Host "--- Étape 5 : Déploiement du Firewall ---" -ForegroundColor Yellow

az network public-ip create -g $RG -n "IP-Firewall" --sku Standard --location $Loc
az network firewall create -g $RG -n "AzureFireWall" --location $Loc --sku "AZFW_VNet" --tier "Standard"
az network firewall ip-config create -g $RG -f "AzureFireWall" -n "FW-Config" --public-ip-address "IP-Firewall" --vnet-name "VnetHub"

############################### Étape 6 & 8 : Routage (UDR)


Write-Host "--- Étape 6 & 8 : Tables de Routage ---" -ForegroundColor Magenta

az network route-table create -g $RG -n "UdrSpoke1" --location $Loc
az network route-table create -g $RG -n "UdrSpoke2" --location $Loc

$FW_IP = Read-Host "Veuillez entrer l'IP privée de l'Azure Firewall (ex: 10.0.2.4)"

az network route-table route create -g $RG --route-table-name "UdrSpoke1" -n "To-Spoke2" --address-prefix "172.16.0.0/24" --next-hop-type VirtualAppliance --next-hop-ip-address $FW_IP
az network route-table route create -g $RG --route-table-name "UdrSpoke2" -n "To-Spoke1" --address-prefix "192.168.0.0/24" --next-hop-type VirtualAppliance --next-hop-ip-address $FW_IP

az network vnet subnet update -g $RG --vnet-name "VnetSpoke1" -n "Prod" --route-table "UdrSpoke1"
az network vnet subnet update -g $RG --vnet-name "VnetSpoke2" -n "Prod" --route-table "UdrSpoke2"

##################################### Étape 7 : Peering Bidirectionnel 


Write-Host "--- Étape 7 : Établissement des Peerings ---" -ForegroundColor Magenta

# Hub <-> Spoke 1
az network vnet peering create -g $RG --name "HubToSpoke1" --vnet-name "VnetHub" --remote-vnet "VnetSpoke1" --allow-vnet-access --allow-forwarded-traffic
az network vnet peering create -g $RG --name "Spoke1ToHub" --vnet-name "VnetSpoke1" --remote-vnet "VnetHub" --allow-vnet-access --allow-forwarded-traffic

# Hub <-> Spoke 2
az network vnet peering create -g $RG --name "HubToSpoke2" --vnet-name "VnetHub" --remote-vnet "VnetSpoke2" --allow-vnet-access --allow-forwarded-traffic
az network vnet peering create -g $RG --name "Spoke2ToHub" --vnet-name "VnetSpoke2" --remote-vnet "VnetHub" --allow-vnet-access --allow-forwarded-traffic

######################################## Étape 9 : Règles Network Firewall


Write-Host "--- Étape 9 : Règles de filtrage Firewall ---" -ForegroundColor Yellow

az network firewall network-rule create -g $RG -f "AzureFireWall" --collection-name "Allow-InterSpoke" --priority 100 --action Allow --name "InterSpoke-Ping" --protocols ICMP --source-addresses "192.168.0.0/24" "172.16.0.0/24" --destination-addresses "192.168.0.0/24" "172.16.0.0/24" --destination-ports "*"

#################################### Étape 10 : Azure Bastion


Write-Host "--- Étape 10 : Déploiement d'Azure Bastion ---" -ForegroundColor Cyan

az network public-ip create -g $RG -n "IP-Bastion" --sku Standard --location $Loc
az network bastion create -g $RG -n "AzureBastion" --public-ip-address "IP-Bastion" --vnet-name "VnetHub" --location $Loc


################################### Étape 11 : Voir les Ressources


$groups = az resource list -g $RG --query "sort_by([], &type)" -o json | ConvertFrom-Json
foreach ($group in $groups | Group-Object type) {
    $categoryName = ($group.Name.Split('/')[-1]).ToUpper()
    Write-Host "`n┌──────────────────────────────────────────────────────────┐" -ForegroundColor Cyan
    Write-Host "  [#] CATEGORY : $categoryName ($($group.Count))" -ForegroundColor Cyan
    Write-Host "└──────────────────────────────────────────────────────────┘" -ForegroundColor Cyan
    $group.Group | ForEach-Object {
        $statusSymbol = if ($_.provisioningState -eq "Succeeded") { "✔" } else { "✘" }
        [PSCustomObject]@{ " STATUT" = "$statusSymbol $($_.provisioningState)"; " NOM" = $_.name; " TYPE" = ($_.type.Split('/')[-1]) }
    } | Format-Table -AutoSize | Out-String | Write-Host -ForegroundColor White
}

############################# Étape 12 & 13 : Activation du Ping (OS)
######################## Connectez-vous via Bastion et exécutez dans la VM :

New-NetFirewallRule -DisplayName "Allow ICMPv4-In" -Protocol ICMPv4 -IcmpType 8 -RemoteAddress Any -Action Allow


############## Étape 14 : Suppression 


Write-Host "⚠️  SUPPRESSION DE L'INFRASTRUCTURE EN COURS..." -ForegroundColor Red
az group delete --name $RG --yes --no-wait