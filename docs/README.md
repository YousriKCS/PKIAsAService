# PKI as a Service

## Auteurs

Yousri Khalfallah
Anass El Hamdaoui

## Onderwijsinstelling

KdG Hogeschool
Toegepaste Informatica – Systeem- en Netwerkbeheer

## Academiejaar

2025 – 2026

## Stagebedrijf

FlowFactor

FlowFactor is een Belgische cloud- en DevOps-consultancy die organisaties helpt bij het bouwen van schaalbare, veilige en geautomatiseerde cloudinfrastructuren. Het bedrijf focust op Infrastructure as Code, cloud-native architecturen en moderne DevOps-praktijken.


# Projectbeschrijving

Dit project richt zich op het ontwerp en de implementatie van een **PKI as a Service platform** dat het beheer van certificaten automatiseert binnen moderne cloudomgevingen.

Public Key Infrastructure is essentieel voor het beveiligen van communicatie tussen systemen. Het manueel beheren van certificaten is echter complex en gevoelig voor fouten. Het doel van dit project is om een geautomatiseerde oplossing te ontwikkelen die instaat voor:

* Uitgifte van certificaten
* Vernieuwing van certificaten
* Intrekking van certificaten
* Veilige distributie van certificaten

Het platform integreert zowel interne als externe Certificate Authorities om **interne service-communicatie** en **publieke HTTPS-endpoints** te ondersteunen.

Het systeem wordt uitgerold in een **cloud-native omgeving** met behulp van container-orchestratie en infrastructuurautomatisering.



# Technologieën en Tools

Dit project maakt gebruik van verschillende moderne DevOps- en cloudtechnologieën.

## Infrastructuur

Terraform
Wordt gebruikt om infrastructuur te provisioneren en te beheren via Infrastructure as Code.

OVHcloud
Cloudprovider waarop de infrastructuur en Kubernetes-omgeving worden gehost.

## Container Orchestratie

Kubernetes
Wordt gebruikt om containerized applicaties te beheren en te orchestreren.

## PKI en Security

HashiCorp Vault
Wordt gebruikt als interne PKI-service voor het uitgeven en beheren van interne certificaten.

Let's Encrypt (ACME-protocol)
Wordt gebruikt als externe Certificate Authority voor publiek toegankelijke services.

## Netwerk

Kubernetes Ingress Controller
Beheert inkomend extern verkeer en verzorgt HTTPS-terminatie met certificaten van Let's Encrypt.


# Architectuuroverzicht

Het systeem is opgebouwd volgens een gelaagde architectuur.

## Infrastructuurlaag

Terraform voorziet en beheert de infrastructuur op OVHcloud. Deze laag zorgt ervoor dat de volledige omgeving reproduceerbaar en automatisch kan worden uitgerold.

Componenten:

* OVHcloud infrastructuur
* Kubernetes cluster
* Netwerkresources

## Platformlaag

Het Kubernetes cluster host de applicatieservices en de PKI-infrastructuur.

Componenten:

* Web Service Pod
* API / Interne Service Pod
* Ingress Controller

## Securitylaag

Het beheer van certificaten gebeurt via twee verschillende systemen afhankelijk van het gebruik.

Interne communicatie tussen services wordt beveiligd met certificaten die worden uitgegeven door HashiCorp Vault.

Extern verkeer maakt gebruik van certificaten uitgegeven door Let's Encrypt.


# Werking van het Systeem

## Uitrollen van de infrastructuur

Terraform wordt gebruikt om de infrastructuur op OVHcloud te deployen en te beheren. Het Kubernetes cluster wordt automatisch geprovisioned en geconfigureerd om de platformcomponenten te hosten.

## Interne certificaatstroom

Interne services die draaien binnen het Kubernetes cluster vragen certificaten aan bij HashiCorp Vault.

De workflow verloopt als volgt:

1. Een interne service vraagt een certificaat aan bij Vault
2. Vault genereert een certificaat via de interne CA
3. Het certificaat wordt geleverd aan de service
4. Veilige interne communicatie wordt opgezet

Dit mechanisme maakt veilige service-tot-service communicatie binnen het cluster mogelijk.

## Externe certificaatstroom

Publiek toegankelijke services verkrijgen certificaten via Let's Encrypt met behulp van het ACME-protocol.

De workflow verloopt als volgt:

1. Let's Encrypt valideert het domein
2. De Ingress Controller vraagt een certificaat aan
3. Het certificaat wordt uitgegeven en gekoppeld aan de Ingress
4. Externe gebruikers maken een beveiligde HTTPS-verbinding

Hierdoor wordt al het externe verkeer versleuteld en publiek vertrouwd.


# Doelstellingen van het Project

De belangrijkste doelstellingen van dit project zijn:

* Het automatiseren van het volledige certificaatbeheer
* Het voorzien van veilige interne service-communicatie
* Het mogelijk maken van veilige externe HTTPS-endpoints
* Het demonstreren van infrastructuurautomatisering met Terraform
* Het bouwen van een schaalbare cloud-native PKI-oplossing


# Mogelijke Toekomstige Verbeteringen

Mogelijke uitbreidingen van het platform zijn:

* automatische rotatie van certificaten
* monitoring en waarschuwingen bij certificaatvervaldata

