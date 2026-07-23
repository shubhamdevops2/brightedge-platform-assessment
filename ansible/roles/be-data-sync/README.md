# be-data-sync

Ansible role to deploy the data-sync FastAPI service on CentOS/Rocky 8 VMs.

## Requirements
- CentOS/Rocky 8
- Python 3.9 available via yum
- Git access to the data-sync repository

## Role Variables

| Variable | Default | Description |
|---|---|---|
| `data_sync_app_env` | `staging` | Application environment |
| `data_sync_redis_host` | `redis-master.staging.svc.cluster.local` | Redis host |
| `data_sync_log_level` | `INFO` | Log level |
| `data_sync_workers` | `4` | Uvicorn worker count |
| `data_sync_max_connections` | `100` | Max connections |
| `data_sync_repo_url` | `https://github.com/brightedge/data-sync.git` | Git repo URL |
| `data_sync_install_dir` | `/srv/data-sync` | Installation directory |
| `data_sync_venv_dir` | `/srv/data-sync/venv` | Virtualenv directory |
| `data_sync_version` | `main` | Git branch/tag to deploy |

## Usage

```bash
# Install only
ansible-playbook playbooks/playbook-data-sync.yml -i inventory.ini --tags install

# Deploy only
ansible-playbook playbooks/playbook-data-sync.yml -i inventory.ini --tags deploy

# Full run
ansible-playbook playbooks/playbook-data-sync.yml -i inventory.ini
```

## Dependencies
None