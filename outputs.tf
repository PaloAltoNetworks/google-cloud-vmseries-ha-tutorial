output "ATTENTION" {
  value = "The firewalls take ~10 minutes to boot after the apply completes. Wait before logging in or testing."
}

output "EXTERNAL_LB_IP" {
  description = "Address of the inbound forwarding rule on the external load balancer."
  value       = google_compute_address.extlb_inbound_ip.address
}