#!/bin/bash
# Wait for internet access through the VM-Series, then install a sample web application.
until curl -fsS -o /dev/null --max-time 3 http://www.gstatic.com/generate_204; do
  echo "waiting for internet connection..."
  sleep 10
done
echo "internet connection available!"

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y apache2 php libapache2-mod-php

rm -f /var/www/html/index.html
curl -fsS -o /var/www/html/index.php \
  https://raw.githubusercontent.com/PaloAltoNetworks/google-cloud-vmseries-ha-tutorial/main/scripts/showheaders.php
systemctl restart apache2

