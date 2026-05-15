.PHONY: help init plan apply deploy backup restore logs clean

ENV ?= dev
PROVIDER ?= hetzner

help:
	@echo "Available commands:"
	@echo "  make init         - Initialize infrastructure"
	@echo "  make plan         - Plan changes"
	@echo "  make apply        - Apply infrastructure"
	@echo "  make deploy       - Deploy application"
	@echo "  make backup       - Create backup"
	@echo "  make logs         - View logs"
	@echo "  make clean        - Clean up"

init:
	cd infrastructure/terraform && terraform init

plan: init
	cd infrastructure/terraform && terraform plan -var="environment=$(ENV)"

apply: plan
	cd infrastructure/terraform && terraform apply -auto-approve -var="environment=$(ENV)"

deploy:
	./scripts/deploy/deploy.sh $(ENV)

backup:
	./scripts/backup/backup.sh

logs:
	docker service logs -f hoop_$(SERVICE)

clean:
	docker stack rm hoop
	cd infrastructure/terraform && terraform destroy -auto-approve
