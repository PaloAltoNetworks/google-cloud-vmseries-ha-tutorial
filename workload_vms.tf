# ----------------------------------------------------------------------------------------------------------------
# Create VMs for testing purposes.
# ----------------------------------------------------------------------------------------------------------------
locals {
  # Traffic between VMs with this network tag is routed through the VM-Series.
  pbr_tag = "${local.prefix}inspection-tag"
}

resource "google_compute_instance" "workload_vm1" {
  count                     = (var.create_workload_vms ? 1 : 0)
  name                      = "${local.prefix}vm1"
  project                   = var.project_id
  machine_type              = "n2-standard-2"
  zone                      = data.google_compute_zones.main.names[0]
  allow_stopping_for_update = true
  tags                      = [local.pbr_tag]

  metadata = {
    serial-port-enable = true
    ssh-keys           = "paloalto:${file(var.public_key_path)}"
    session-server-ip  = cidrhost(var.cidr_trust, 6)
  }

  boot_disk {
    initialize_params {
      image = "projects/debian-cloud/global/images/family/debian-13"
    }
  }

  network_interface {
    subnetwork = module.vpc_trust.subnets_ids[0]
    network_ip = cidrhost(var.cidr_trust, 5)
  }

  # Runs on every boot, so each step is safe to repeat.
  metadata_startup_script = <<-SCRIPT
    #!/bin/bash
    # create-sessions: opens an interactive session to vm2 through the VM-Series.
    cat > /usr/local/bin/create-sessions <<'EOF'
    #!/bin/bash
    SERVER=$(curl -fsS -H 'Metadata-Flavor: Google' \
      http://metadata.google.internal/computeMetadata/v1/instance/attributes/session-server-ip)
    echo "Connecting to vm2 ($SERVER) through the VM-Series. Type a message and press Enter. Ctrl+C to quit."
    exec nc "$SERVER" 7777
    EOF
    chmod 755 /usr/local/bin/create-sessions

    # Wait for internet access through the firewalls, then install the web server and netcat.
    until curl -fsS -o /dev/null --max-time 3 http://www.gstatic.com/generate_204; do
      echo "waiting for internet connection..."
      sleep 10
    done
    echo "internet connection available!"

    if ! dpkg -s apache2 netcat-openbsd >/dev/null 2>&1; then
      export DEBIAN_FRONTEND=noninteractive
      apt-get update
      apt-get install -y apache2 netcat-openbsd
    fi
  SCRIPT
}


# ----------------------------------------------------------------------------------------------------------------
# Create a session server and route traffic between the test VMs through the VM-Series.
# ----------------------------------------------------------------------------------------------------------------

resource "google_compute_instance" "workload_vm2" {
  count        = (var.create_workload_vms ? 1 : 0)
  name         = "${local.prefix}vm2"
  project      = var.project_id
  machine_type = "e2-small"
  zone         = data.google_compute_zones.main.names[0]
  tags         = [local.pbr_tag]

  metadata = {
    serial-port-enable = true
    ssh-keys           = "paloalto:${file(var.public_key_path)}"
    session-server     = file("${path.module}/scripts/session-server.py")
  }

  boot_disk {
    initialize_params {
      image = "projects/debian-cloud/global/images/family/debian-13"
    }
  }

  network_interface {
    subnetwork = module.vpc_trust.subnets_ids[0]
    network_ip = cidrhost(var.cidr_trust, 6)
  }

  # Runs on every boot, so each step is safe to repeat.
  metadata_startup_script = <<-SCRIPT
    #!/bin/bash
    # Install session-server from instance metadata and run it as a service.
    curl -fsS -H 'Metadata-Flavor: Google' -o /usr/local/bin/session-server \
      http://metadata.google.internal/computeMetadata/v1/instance/attributes/session-server
    chmod 755 /usr/local/bin/session-server

    until command -v python3 >/dev/null; do
      apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y python3 || sleep 10
    done

    cat > /etc/systemd/system/session-server.service <<'EOF'
    [Unit]
    Description=Echo service for testing session failover
    After=network-online.target

    [Service]
    ExecStart=/usr/local/bin/session-server
    Restart=always
    DynamicUser=yes

    [Install]
    WantedBy=multi-user.target
    EOF
    systemctl daemon-reload
    systemctl enable session-server
    systemctl restart session-server
  SCRIPT
}


resource "google_compute_route" "default_to_vmseries" {
  count        = (var.create_workload_vms ? 1 : 0)
  name         = "${local.prefix}default-to-vmseries-intlb"
  dest_range   = "0.0.0.0/0"
  network      = module.vpc_trust.network_id
  next_hop_ilb = google_compute_forwarding_rule.intlb.id
  priority     = 100
}

# Route intra-subnet traffic to the VM-Series for inspection.
resource "google_network_connectivity_policy_based_route" "test_vms" {
  count           = (var.create_workload_vms ? 1 : 0)
  name            = "${local.prefix}test-vms-via-vmseries"
  network         = module.vpc_trust.network_id
  next_hop_ilb_ip = google_compute_forwarding_rule.intlb.ip_address

  virtual_machine {
    tags = [local.pbr_tag]
  }

  filter {
    protocol_version = "IPV4"
    src_range        = var.cidr_trust
    dest_range       = var.cidr_trust
  }
}