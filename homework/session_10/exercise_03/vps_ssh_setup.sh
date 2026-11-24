#!/bin/bash

## Create SSH key pair on local device
ssh-keygen -t id25519 -C "phuongtv_vps_key"

## Copy public key to vps
ssh-copy-id -i ~/.ssh/id_ed25519.pub phuongtv@221.121.2.102

## ssh to vps and config
ssh phuongtv@221.121.2.102

sudo nano /etc/ssh/sshd_config

### edit PermitRootLogin no, PasswordAuthentication no, PubkeyAuthentication yes

sudo systemctl restart ssh