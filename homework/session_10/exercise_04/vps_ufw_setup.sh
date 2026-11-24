#!/bin/bash

## Setup default rules
sudo ufw default deny incoming # block all connection to vps default

sudo ufw default allow outgoing # permit vps to connect with internet to install packages, clone repo...

## Allow necesary ports
sudo ufw allow 22/tcp

sudo ufw allow 80/tcp

sudo ufw allow 443/tcp

## Active firewall
sudo ufw enable

## Check firewall

sudo ufw status verbose

# Run container 1 on port 8080
docker run -d --name nginx-test-1 -p 8080:80 nginx

# Run container 2 on port 8081
docker run -d --name nginx-test-2 -p 8081:80 nginx