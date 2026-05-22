# PKI as a Service


##  Auteurs

**Yousri Khalfallah** &
**Anass El Hamdaoui**



##  Onderwijsinstelling

**KdG Hogeschool**
Toegepaste Informatica – Systeem- en Netwerkbeheer



##  Academiejaar

2025 – 2026



##  Stagebedrijf

**FlowFactor**

FlowFactor is een Belgische cloud- en DevOps-consultancy die organisaties ondersteunt bij het bouwen van schaalbare, veilige en geautomatiseerde cloudinfrastructuren.
Het bedrijf specialiseert zich in **Infrastructure as Code**, **cloud-native architecturen** en **moderne DevOps-praktijken**.



#  Projectbeschrijving

Dit project richt zich op het ontwerpen en implementeren van een **PKI as a Service platform** dat het beheer van digitale certificaten automatiseert binnen moderne cloudomgevingen.

Public Key Infrastructure (PKI) speelt een cruciale rol in het beveiligen van communicatie tussen systemen. Het manueel beheren van certificaten kan echter complex zijn en is vaak gevoelig voor fouten.

Daarom heeft dit project als doel een geautomatiseerde oplossing te ontwikkelen die instaat voor:

*  Certificaatuitgifte
*  Certificaatvernieuwing
*  Certificaatintrekking
*  Veilige distributie van certificaten

Het platform combineert zowel **interne** als **externe Certificate Authorities** om veilige communicatie mogelijk te maken voor:

* interne services
* publieke HTTPS-endpoints

De oplossing wordt uitgerold in een **cloud-native omgeving** met behulp van container orchestration en infrastructuurautomatisering.


# Technologieën en Tools

Voor dit project worden verschillende moderne **DevOps- en cloudtechnologieën** gebruikt.

##  Infrastructuur

**Terraform**
Infrastructure as Code tool om infrastructuur automatisch te provisioneren.

**OVHcloud**
Cloudprovider waarop de infrastructuur en Kubernetes-omgeving worden gehost.


##  Container Orchestratie

**Kubernetes**

Wordt gebruikt om containerized applicaties te orchestreren en beheren.



## PKI en Security

**HashiCorp Vault**

Wordt gebruikt als interne PKI-service voor:

* het uitgeven van interne certificaten
* certificaatbeheer
* beveiligde servicecommunicatie

**Let's Encrypt (ACME)**

Wordt gebruikt als externe Certificate Authority voor publiek vertrouwde HTTPS-certificaten.



##  Netwerk

**Kubernetes Ingress Controller**

Verantwoordelijk voor:

* inkomend extern verkeer
* HTTPS termination
* integratie met Let's Encrypt



#  Architectuuroverzicht

De oplossing is opgebouwd volgens een **gelaagde architectuur**, waarbij infrastructuur, platform en beveiliging duidelijk gescheiden zijn.



## Infrastructuurlaag

De infrastructuur wordt automatisch uitgerold met **Terraform** op het **OVHcloud-platform**.

Deze laag bevat:

* OVHcloud infrastructuur
* Kubernetes cluster
* netwerkconfiguratie



## Platformlaag

Het **Kubernetes cluster** vormt het platform waarop alle applicaties en services draaien.

Componenten:

* Web Service Pod
* API / Interne Service Pod
* Ingress Controller



## Securitylaag

Het certificaatbeheer wordt opgesplitst in **interne** en **externe** certificaten.

### Interne certificaten

Worden beheerd door **HashiCorp Vault** en gebruikt voor veilige communicatie tussen services.

### Externe certificaten

Worden uitgegeven door **Let's Encrypt** voor publiek toegankelijke services via HTTPS.



#  Werking van het systeem

##  Infrastructure Deployment

Terraform wordt gebruikt om de volledige infrastructuur automatisch te deployen op OVHcloud.
Het Kubernetes cluster wordt hierbij geconfigureerd om de verschillende platformcomponenten te hosten.



##  Interne certificaatstroom

Interne services die binnen het Kubernetes cluster draaien, kunnen certificaten aanvragen bij **HashiCorp Vault**.

Workflow:

1. Een interne service vraagt een certificaat aan bij Vault
2. Vault genereert een certificaat via de interne Certificate Authority
3. Het certificaat wordt teruggestuurd naar de service
4. De service kan veilig communiceren met andere services

Dit maakt **service-to-service beveiliging** mogelijk binnen het cluster.



##  Externe certificaatstroom

Publiek toegankelijke services verkrijgen certificaten via **Let's Encrypt** met behulp van het **ACME-protocol**.

Workflow:

1. Let's Encrypt valideert het domein
2. De Ingress Controller vraagt een certificaat aan
3. Het certificaat wordt gekoppeld aan de Ingress
4. Externe gebruikers verbinden via **HTTPS**

Hierdoor wordt al het externe verkeer veilig versleuteld.



#  Doelstellingen van het project

De belangrijkste doelstellingen van dit project zijn:

* automatiseren van certificaatbeheer
* veilige interne servicecommunicatie
* veilige externe HTTPS-connecties
* infrastructuurautomatisering met Terraform
* bouwen van een schaalbare cloud-native PKI-oplossing



#  Toekomstige uitbreidingen

Mogelijke uitbreidingen van het platform:

* automatische certificaatrotatie
* monitoring van certificaatverval

