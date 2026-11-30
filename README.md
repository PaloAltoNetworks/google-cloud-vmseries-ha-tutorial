# VM-Series Active/Passive HA on Google Cloud


[![Palo Alto Networks + Google Cloud Tutorials](https://img.shields.io/badge/Palo_Alto_Networks-More_Google_Cloud_Tutorials_%E2%86%92-4285F4?style=for-the-badge&logo=paloaltonetworks&logoColor=white&labelColor=FA582D)](https://paloaltonetworks.github.io/google-cloud-tutorials)

This tutorial creates a pair of Active/Passive VM-Series firewalls on Google Cloud.  This deployment model provides solutions for the following key use-cases:

* Maintaining session continuity through stateful failover between the VM-Series firewalls.
* Terminating IPsec tunnels directly to the VM-Series firewall through the external load balancer.
* Preserving the original client IP address for internet inbound traffic to internal applications protected by the VM-Series firewalls.

The autoscale architecture is recommended in most use-cases.  Please see [VM-Series on Google Cloud](https://cloud.google.com/architecture/partners/palo-alto-networks-ngfw) for more information on VM-Series deployment models.


## Architecture

In this model, each VM-Series firewall belongs to an unmanaged instance group. Only the primary VM-Series firewall receives network traffic from Google Cloud load balancers. The health check configured on the load balancers determines the HA state of the primary VM-Series firewall. If the health check fails on the primary VM-Series firewall, the load balancers send all traffic, including existing sessions, to the secondary VM-Series firewall. At that point, the secondary VM-Series firewall becomes the primary firewall.

> [!NOTE]
> The VM-Series firewalls synchronize session state over the HA2 interface.  During a failure event, the [connection tracking](https://cloud.google.com/load-balancing/docs/network/networklb-backend-service#tracking-mode) policy on the load balancers moves existing connections to the new active firewall, which already has their session state.


![Overview Diagram](images/diagram.png)



<table border="1"> <!-- Adding a border for visibility -->
    <tr>
        <td colspan="2"><b>Resources</b></td>
    </tr>
    <tr>
        <td><code>VM-Series</code></td>
        <td>
            <ul>
                <li>2 x VM-Series are deployed to separate zones within a region.</li>
                <li>Each firewall belongs to an unmanaged instance group.</li>
                <li>Each instance group is a backend of both the internal and external load balancers.</li>
            </ul>
        </td>
    </tr>
    <tr>
        <td><code>External LB</code></td>
        <td>
            An external pass-through load balancer with two forwarding rules:
            <ul>
                <li><b>Rule 1:</b> Forwards internet inbound traffic to the VM-Series untrust interface.</li>
                <li><b>Rule 2:</b> Serves as the source NAT address for outbound internet traffic, so return traffic comes back through the load balancer to the active firewall.</li>
            </ul>
        </td>
    </tr>
    <tr>
        <td><code>Internal LB</code></td>
        <td>
            An internal pass-through load balancer with a single forwarding rule. Traffic from workload networks uses the load balancer's forwarding rule as the next hop within their VPC route table.
        </td>
    </tr>
    <tr>
        <td><code>Policy-based route</code></td>
        <td>
            Sends traffic between the test VMs in the trust subnet (<code>vm1</code> and <code>vm2</code>) to the internal load balancer, so the VM-Series inspects it.
        </td>
    </tr>
    <tr>
        <td colspan="2"><b>VPC Networks</b></td>
    </tr>
    <tr>
        <td><code>Mgmt VPC</code></td>
        <td>
            Contains the VM-Series MGT interfaces. This interface also serves as the HA1 interface.
        </td>
    </tr>
    <tr>
        <td><code>HA2 VPC</code></td>
        <td>
            Contains the VM-Series HA2 interfaces.
        </td>
    </tr>
    <tr>
        <td><code>Untrust VPC</code></td>
        <td>
            Serves as the internet gateway for resources within the trust VPC.
        </td>
    </tr>
    <tr>
        <td><code>Trust VPC</code></td>
        <td>
            Contains the workloads protected by the VM-Series. This VPC can also serve as a hub network with multiple VPCs peered to it.
        </td>
    </tr>
</table>



> [!IMPORTANT]
> After deployment, the load balancer's health checks will only pass on the **active** VM-Series firewall.  This is because the dataplane of the passive firewall is inactive and is unable to pass the health checks.  During a failure event, the passive firewall becomes active and the health checks will pass. 

## Prepare for deployment

1. In Cloud Shell, enable the required APIs, generate an SSH key, and clone the repository.

    ```
    gcloud services enable compute.googleapis.com networkconnectivity.googleapis.com
    ssh-keygen -f ~/.ssh/panw-tutorial -t rsa
    git clone https://github.com/PaloAltoNetworks/google-cloud-vmseries-ha-tutorial
    cd google-cloud-vmseries-ha-tutorial
    ```

2. Create a `terraform.tfvars` file.

    ```
    cp terraform.tfvars.example terraform.tfvars
    ```

3. Edit the `terraform.tfvars` file and set values for the following variables:

    | Variable      | Description                                    |
    |-----------------|----------------------------------------------------------------------------------|
    | `project_id`      | Set to your Google Cloud deployment project.                                     |
    | `public_key_path` | Set to the public key you created previously (`~/.ssh/panw-tutorial.pub`).       |
    | `mgmt_allow_ips`  | Set to a list of IPv4 ranges that can access the VM-Series management interface. |
    | `prefix`          | (Optional) If set, this string will be prepended to the created resources.       |
    | `create_workload_vms` | (Optional) Set to `false` to skip creating the workload VMs used for testing. |
    | `vmseries_image_name`          | (Optional) Defines the VM-Series image to deploy.  A full list of images can be found [here](https://docs.paloaltonetworks.com/vm-series/deployment/public-cloud/set-up-the-vm-series-firewall-on-google-cloud-platform/deploy-the-vm-series-firewall-on-gcp/use-custom-templates-or-the-gcloud-cli-to-deploy-the-vm-series-firewall).       |

4. (Optional) If you are using a BYOL image (e.g. `vmseries-flex-byol-*`), the license can be applied during deployment by adding your VM-Series authcode to `bootstrap_files/authcodes`.

5. Save your `terraform.tfvars` file.


## Deployment
When no further changes are necessary in the configuration, deploy the resources:

1. Initialize and apply the Terraform plan.  

    ```
    terraform init
    terraform apply
    ```

2. Enter `yes` to start the deployment.

3. After all the resources are created, Terraform displays the following message:

    ```
    Apply complete! Resources: 72 added, 0 changed, 0 destroyed.

    Outputs:

    ATTENTION = "The firewalls take ~10 minutes to boot after the apply completes. Wait before logging in or testing."
    EXTERNAL_LB_URL = "http://1.1.1.1"
    ```

---
> [!CAUTION]
> **After the apply completes, it may take ~10 minutes for the VM-Series to become available.**
---

## Access the VM-Series firewalls

Set a password for the `admin` user on the active firewall.  The password syncs to the standby firewall when you commit.

1. In Cloud Shell, save the management addresses of both firewalls to environment variables.

    ```
    read ACTIVE_FW_IP STANDBY_FW_IP <<< "$(gcloud compute instances list \
        --filter='tags.items=(panw-tutorial) AND name~vmseries' \
        --sort-by=name \
        --format='value(networkInterfaces[1].accessConfigs[0].natIP, networkInterfaces[1].networkIP)' \
        | awk '{printf "%s ", $1}')"

    echo "Active firewall:  https://$ACTIVE_FW_IP"
    echo "Standby firewall: https://$STANDBY_FW_IP"
    ```

> [!TIP]
> If the management interfaces do not have public addresses, the variables are set to their private addresses.  Run the remaining steps from a network that can reach the management VPC.

2. SSH to the active firewall with your private SSH key.

    ```
    ssh admin@$ACTIVE_FW_IP -i ~/.ssh/panw-tutorial
    ```

3. Set a password for the `admin` user.  Enter the password twice when prompted.

    ```
    configure
    set mgt-config users admin password
    ```

4. Commit the changes, then enter `exit` twice to close the session.

    ```
    commit
    ```

5. Open the firewall's management GUI in a web browser and log in with the `admin` user and your password.  Keep both tabs open to test failover.

    ```
    echo https://$ACTIVE_FW_IP
    echo https://$STANDBY_FW_IP
    ```











## Access the Active VM-Series firewall

To access the VM-Series user interface, a password must be set for the `admin` user.

1. In Cloud Shell, save the management address of the primary firewall to an environment variable.

    ```
    export FW_IP=$(gcloud compute instances list \
        --filter='tags.items=(panw-tutorial) AND name~vmseries01' \
        --format='value(networkInterfaces[1].accessConfigs[0].natIP, networkInterfaces[1].networkIP)' \
        | awk '{print $1}')

    echo Primary NGFW IP is: $FW_IP
    ```

2. SSH to the primary firewall with your private SSH key.

    ```
    ssh admin@$FW_IP -i ~/.ssh/panw-tutorial
    ```

> [!TIP]
> If the management interface does not have a public address, `FW_IP` is set to its private address.  Run the SSH command from a network that can reach the management VPC.


3. On the VM-Series, set a password for the `admin` username. 

    ```
    configure
    set mgt-config users admin password
    ```

4. Commit the changes.
    ```
    commit
    ```

5. Enter `exit` twice to terminate the session.

6. Access the VM-Series web interface using a web browser.  Log in with the `admin` user and password.

    ```
    https://<MGMT_IP>
    ```



## Test the Deployment

You can now test the deployment by accessing `vm1` that resides in the trust VPC network.  All of the `vm1` traffic is routed directly through the VM-Series HA pair. 

1. In Cloud Shell, from the repository directory, save the address of the `inbound` forwarding rule on the external load balancer to an environment variable.

    ```
    export EXTERNAL_LB_IP=$(terraform output -raw EXTERNAL_LB_IP)

    echo http://$EXTERNAL_LB_IP
    ```

2. Open the URL from the previous step in a web browser to access the web service on `vm1` through the VM-Series firewall.

    <img src="images/web.png" width="500">

3. Use the same address to open an SSH session through the VM-Series to `vm1`.

    ```
    ssh paloalto@$EXTERNAL_LB_IP -i ~/.ssh/panw-tutorial
    ```

> [!NOTE]
> `EXTERNAL_LB_IP` is the address of the `inbound` forwarding rule on the ***external*** load balancer.  The VM-Series inspects and translates the request from the `inbound` forwarding rule to `vm1`.

4. On `vm1`, check the egress address.  The output is the address of the `outbound` forwarding rule on the external load balancer.

    ```
    curl https://icanhazip.com
    ```

> [!NOTE]
> Egress traffic from `vm1` is routed to the ***internal*** load balancer's forwarding rule.  The VM-Series inspects and translates the request to the `outbound` forwarding rule on the ***external*** load balancer.

5. On `vm1`, open an interactive session to `vm2` in the same subnet.  A policy-based route sends this traffic through the VM-Series.

    ```
    create-sessions
    ```

6. Type `hello` and press **Enter**.  `vm2` replies with the session number and the time the session opened.

    ```
    Connecting to vm2 (10.0.2.6) through the VM-Series. Type a message and press Enter. Ctrl+C to quit.
    vm2: connected. This is session 1, opened 17:20:01.
    hello
    vm2: received "hello" | session 1, opened 17:20:01 | message 1
    ```

    Leave this session open for the rest of the test.

7. In Cloud Shell, retrieve the management addresses of both VM-Series firewalls.  Log in to each firewall's web interface with `https://<MGMT_IP>`.

    ```
    gcloud compute instances list \
        --filter='tags.items=(panw-tutorial) AND name~vmseries' \
        --format='table(name, networkInterfaces[1].accessConfigs[0].natIP:label=PUBLIC_IP)'
    ```

8. After login, take note of the HA Status in the bottom right corner on each firewall.

    <b>Active Firewall</b></br>
    <img src="images/image1.png" width="350">

    <b>Passive Firewall</b></br>
    <img src="images/image2.png" width="350">

9. Perform a user initiated failover.
   1. On the ***Active Firewall***, go to the **Device → High Availability → Operational Commands**.
   2. Click **Suspend local device for high availability**.
        <img src="images/image3.png" width="630">
   3. When prompted, click **OK** to initiate the failover.</br>
        <img src="images/image4.png" width="285">

10. You should notice your SSH session to `vm1` is still active.  This indicates the session successfully failed over between the VM-Series firewalls.

11. In the `create-sessions` session, type another message and press **Enter**.  The reply can take a few seconds while the load balancers move traffic to the new active firewall.

    ```
    after failover
    vm2: received "after failover" | session 1, opened 17:20:01 | message 2
    ```

    The reply shows the same session number and start time as before the failover.  This indicates the session to `vm2` was carried over to the new active firewall.

> [!NOTE]
> If no reply arrives, press `Ctrl+C` and run `create-sessions` again.  A new session number (`session 2`) means the original session was not carried over.

12. Press `Ctrl+C` to close the session.

## (Optional) Onboard Internet Applications
You can secure multiple internet facing applications through the VM-Series firewall. This is done by mapping the addresses/ports from external forwarding rules to NAT policies defined on the VM-Series firewall.

In this section, onboard a new web application by creating a forwarding rule on the external load balancer along with a corresponding NAT policy on the VM-Series. 


### Create an application VM
In Cloud Shell, deploy a new virtual machine (`app-vm`) to a subnet within the trust VPC network.  The `app-vm` installs a simple web application through its metadata startup script (`/scripts/app_startup.sh`).

1. In Cloud Shell, set environment variables for your `PROJECT_ID`, `REGION`, `ZONE`, & `SUBNET` for the application environment.

    <p><pre>
    export <i><b>PROJECT_ID</b>=YOUR_PROJECT_ID</i>
    export <i><b>REGION</b>=YOUR_REGION</i>
    export <i><b>ZONE</b>=YOUR_ZONE</i>
    export <i><b>SUBNET</b>=SUBNET_NAME</i></pre></p>

> [!TIP]  
> The `app-vm` can be deployed to any subnet in the `trust-vpc`, or to any VPC connected & routed to the `trust-vpc` (e.g. VPC peering).


2. Create the `app-vm` virtual machine. 

    ```
    gcloud compute instances create app-vm \
        --project=$PROJECT_ID \
        --network-interface subnet=$SUBNET,no-address \
        --zone=$ZONE \
        --machine-type=n2-standard-2 \
        --image-project=debian-cloud \
        --image-family=debian-13 \
        --metadata startup-script-url=https://raw.githubusercontent.com/PaloAltoNetworks/google-cloud-vmseries-ha-tutorial/main/scripts/app_startup.sh
    ```

3. Record the `INTERNAL_IP` address of the new virtual machine.

    **Output**
    <p><pre>
    NAME: app-vm
    ZONE: us-central1-a
    MACHINE_TYPE: n2-standard-2
    PREEMPTIBLE:
    INTERNAL_IP: <i><b>10.0.2.4</b></i>
    EXTERNAL_IP:
    STATUS: RUNNING</pre></p>

> [!NOTE]
> In the VM-Series NAT policy, the `INTERNAL_IP` will be set as the **translated packet's** destination address.  


### Create Forwarding Rule
Create a forwarding rule (`fwd-rule-app-vm`) on the external load balancer.  This rule will be used to distribute internet inbound traffic destined to the `app-vm` through the VM-Series untrust interfaces. 

1. Assign the name of the external load balancer's backend service to an environment variable named `EXTERNAL_LB`.

    ```
    export EXTERNAL_LB=$(gcloud compute backend-services list \
        --filter="loadBalancingScheme:EXTERNAL" \
        --format="get(name)")

    echo $EXTERNAL_LB
    ```

2. Create a new forwarding rule on the external load balancer.

    ```
    gcloud compute forwarding-rules create fwd-rule-app-vm \
        --load-balancing-scheme=EXTERNAL \
        --region=$REGION \
        --ip-protocol=L3_DEFAULT \
        --ports=ALL \
        --backend-service=$EXTERNAL_LB
    ```

    
3. Retrieve the forwarding rule's address.

    ```
    gcloud compute forwarding-rules describe fwd-rule-app-vm \
        --region=$REGION \
        --format='get(IPAddress)'
    ```
    
> [!NOTE]
> In the firewall's NAT rule, the forwarding rule address is set as the **original packet's** destination address.  

### Create NAT Policy
On the VM-Series, create a NAT policy to translate traffic destined to the forwarding rule (`fwd-rule-app-vm`) to the internal IPv4 address of the `app-vm` (e.g. `10.0.2.4`).

1. On the *active* VM-Series, go to **Policies → NAT**.

2. Click **Add** and enter a name for the rule (e.g. `inbound-app-vm`).

3. Configure the **Original Packet** as follows:

    | Field                   | Value                                                        |
    | ----------------------- | ------------------------------------------------------------ |
    | **Source Zone**         | `untrust`                                                    |
    | **Destination Zone**    | `untrust`                                                    |
    | **Service**             | `service-http`                                               |
    | **Destination Address** | The forwarding rule's IPv4 address (e.g. `34.172.143.223`).  |

    <img src="images/nat1.png" width="630">

4. In the **Translated Packet** tab, configure the **Destination Address Translation** as follows:

    | Field                  | Value                                               |
    | ---------------------- | --------------------------------------------------- |
    | **Translation Type**   | `Static IP` or `Dynamic IP`                         |
    | **Translated Address** | The `INTERNAL_IP` of the `app-vm` (e.g. `10.0.2.4`) |

    <img src="images/nat2.png" width="630">

5. Click **OK** to create the rule.

6. Click **Commit** to apply the changes.

7. After the commit completes, access the sample application using the address of the forwarding rule.
    ```
    http://34.172.143.223
    ```
    <img src="images/image5.png" width="400">

8. On the *active* VM-Series, go to **Monitor → Traffic** to view the traffic destined to the `app-vm`. 


## Clean up

To avoid incurring charges to your Google Cloud account for the resources you created in this tutorial, delete all the resources when you no longer need them.

1. (Optional) If you did the **Onboard Internet Applications** section, delete the forwarding rule (`fwd-rule-app-vm`) and application VM (`app-vm`).
    
    ```
    gcloud compute forwarding-rules delete fwd-rule-app-vm \
        --region=$REGION \
        --quiet

    gcloud compute instances delete app-vm \
        --zone=$ZONE \
        --quiet
    ```

2. Run the following command to delete the resources.

    ```
    terraform destroy
    ```
    
    Enter `yes` to delete the resources.

3. After all the resources are deleted, Terraform displays the following message.

    ```
    Destroy complete!
    ```

## Additional information

* Learn about the [VM-Series on Google Cloud](https://docs.paloaltonetworks.com/vm-series/deployment/public-cloud/set-up-the-vm-series-firewall-on-google-cloud-platform).
* Getting started with [Palo Alto Networks PAN-OS](https://docs.paloaltonetworks.com/pan-os). 
* Read about [securing Google Cloud Networks with the VM-Series](https://cloud.google.com/architecture/partners/palo-alto-networks-ngfw).
* Learn about [VM-Series licensing on all platforms](https://docs.paloaltonetworks.com/vm-series/activation-and-onboarding/vm-series-firewall-licensing).
* Use the [VM-Series Terraform modules for Google Cloud](https://registry.terraform.io/modules/PaloAltoNetworks/swfw-modules/google/latest). 