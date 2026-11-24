#!/bin/bash

## ssh to vps by root and paste password
ssh root@221.121.2.102

## update system
sudo apt update && sudo apt upgrade -y

## create user phuongtv
adduser phuongtv
usermod -aG sudo phuongtv

## install docker engine and docker compose plugin
sudo apt-get update

sudo apt-get install ca-certificates curl gnupg -y

sudo install -m 0755 -d /etc/apt/keyrings

curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

sudo chmod a+r /etc/apt/keyrings/docker.gpg

echo \

  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \

  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \

  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null


sudo apt-get update

sudo apt-get install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin -y

## add user phuongtv to group docker

sudo groupadd docker

sudo usermod -aG docker phuongtv

newgrp docker