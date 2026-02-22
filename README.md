# Azure Multi-Region High-Availability .NET Solution

This repository contains a mission-critical, high-availability (HA) architecture deployed on Microsoft Azure. It features a .NET 8.0 web application distributed across two geographic regions with a globally synchronized SQL backend via Failover Groups.

---

## About the Application

The application used for this high-availability demo is the **Microsoft Azure SQL DB Todo Sample**. 

* **Source Code**: [Azure-Samples/dotnetcore-sqldb-tutorial](https://github.com/Azure-Samples/dotnetcore-sqldb-tutorial)
* **Stack**: .NET 8.0 / ASP.NET Core MVC
* **Database**: Entity Framework Core with Azure SQL

---
## Architecture

The system is designed to survive a complete regional outage by leveraging a shared data plane and redundant compute layers across Australia East and Australia Central.

![Architecture Diagram](./rg-ha-demo-001.png)

### Key Components
* **Compute**: Two Azure App Services (Linux) targeting .NET 8.0.
* **Database**: Azure SQL Failover Group with a primary-secondary relationship.
* **Traffic Management**: Azure Front Door (Standard) for global load balancing and SSL offloading.
* **Networking**:
    * Regional VNets connected via **VNet Peering**.
    * **Private Endpoints** ensure database traffic stays off the public internet.
    * **Private DNS Zones** handle internal name resolution.

---

## Infrastructure as Code (Terraform)

The infrastructure is managed using Terraform with the AzureRM provider (v4.58.0).

### Prerequisites
* Terraform CLI
* Azure CLI (authenticated via `az login`)
* .NET 8.0 SDK

### Deployment
1. **Initialize Terraform**:
   ```bash
   terraform init
   ```
2. **Review Plan**:
   ```bash
   terraform plan -var-file="terraform.tfvars"
   ```
3. **Apply Configuration**:
   ```bash
   terraform apply -var-file="terraform.tfvars"
   ```

---

## Post-Deployment & Security Hardening

While Terraform provisions the core infrastructure, the following critical configuration and security hardening steps were performed to ensure a production-ready, active-active environment:

### 1. Global Ingress & Traffic Security
* **Front Door Lockdown**: Configured App Service "Access Restrictions" to deny all public traffic. A rule was added to allow only the `AzureFrontDoor.Backend` Service Tag.
* **Header Verification**: To prevent domain-fronting attacks, the Web App was configured to inspect the `X-Azure-FDID` header, ensuring it only accepts traffic from our specific Front Door instance.
* **Active-Active Routing**: Configured the Front Door Origin Group to include both regional App Services with equal weighting for global load balancing.

### 2. Networking & Private Connectivity
* **Regional VNet Integration**: Each Web App was integrated with its regional Virtual Network using a **Designated Outbound Subnet**, enabling private communication with the database.
* **Database Isolation**: Deployed **Private Endpoints** for each SQL Server into a dedicated `snet-endpoints` subnet.
* **Zero-Trust SQL Access**: Disabled all public network access to the SQL servers. Connectivity is now restricted exclusively to the VNet-integrated App Services via the Azure private backbone.
* **DNS Resolution**: Linked **Private DNS Zones** (`privatelink.database.windows.net`) to both regional VNets to resolve the private IPs of the SQL Failover Group listener.

### 3. Service Connectivity & Application Logic
* **Service Connector**: Created a Service Connector between the App Services and the SQL Failover Group.
* **Connection String Injection**: Configured an environment variable named `MyDbConnection` (required by the Todo app) that references the Failover Group listener. This allows for seamless database failover without application restarts or code changes.

### 4. Database Schema Initialization
* **Schema Creation**: Since the Microsoft Todo sample utilizes Entity Framework but was deployed without automatic migrations, the primary database required manual initialization.
* **DDL Execution**: The following script was executed via the Azure Query Editor on the Primary SQL instance:

```sql
CREATE TABLE [dbo].[Todo] (
    [ID] INT IDENTITY (1, 1) NOT NULL,
    [Description] NVARCHAR (MAX) NULL,
    [CreatedDate] DATETIME NOT NULL,
    CONSTRAINT [PK_dbo.Todo] PRIMARY KEY CLUSTERED ([ID] ASC)
);
```

---

## Variables and Configuration 

The following variables are defined in `variables.tf` and should be configured in your `terraform.tfvars` file to customize the deployment:

### General Settings
* **`project_name`**: A unique prefix used for consistent resource naming (e.g., `ha-demo`).
* **`environment`**: The deployment environment name (e.g., `Production` or `Test`).
* **`common_tags`**: A map of tags to apply to all resources for cost tracking and organization.

### Regional Settings
* **`primary_region`**: The main deployment region for your primary infrastructure (e.g., `australiaeast`).
* **`secondary_region`**: The failover region for your disaster recovery setup (e.g., `australiacentral`).

### Database Configuration
* **`sql_admin_login`**: The username for the SQL Server administrator.
* **`sql_admin_password`**: A secure password for the SQL administrator.
* **`sql_sku`**: The performance tier for the Azure SQL Database (e.g., `Basic`, `S0`, or `GP_Gen5_2`).

### Application & Compute Settings
* **`web_sku`**: The pricing tier for the App Service Plans (e.g., `B1`, `P1v2`).
* **`aspnet_environment`**: Sets the `ASPNETCORE_ENVIRONMENT` variable (e.g., `Development` or `Production`).
* **`frontdoor_sku`**: The tier for Azure Front Door (defaults to `Standard_AzureFrontDoor`).

---

## HA Demo: Failover & Resilience Testing

This setup allows for the simulation of three distinct failure levels to validate the High Availability (HA) architecture.

### 1. SQL Server Failover (Database Resilience)
To simulate a database outage or perform planned maintenance:
1. Access the web app via the Front Door endpoint and add a "Todo" item.
2. In the Azure Portal, navigate to the **SQL Failover Group** resource.
3. Click **Failover**. This swaps the primary and secondary server roles.
4. **Result**: Refresh the app. Because the Service Connector uses the Failover Group Listener endpoint, the application continues to function with zero code or configuration changes.

### 2. App Service Outage (Compute Resilience)
To simulate a single instance failure:
1. Navigate to the **App Service** in your Primary region and click **Stop**.
2. Access the Front Door URL.
3. **Result**: Azure Front Door’s health probes will detect the `403/404/503` status from the primary region and automatically reroute 100% of traffic to the healthy secondary instance. The user experience remains uninterrupted.

### 3. Total Regional Outage (Disaster Recovery)
To simulate a catastrophic regional failure:
1. Stop the **App Service** in the primary region.
2. Perform a **Forced Failover** on the SQL Failover Group to the secondary region.
3. **Result**: This simulates a "warm-standby" recovery. Traffic is rerouted by Front Door, and the secondary database is promoted to primary. This demonstrates the system's ability to remain operational even if an entire Azure data center goes offline.# HA-DEMO
