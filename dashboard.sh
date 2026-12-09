#!/bin/bash
# Starts the partner dashboard on http://127.0.0.1:8095 (user "ops", password DASHBOARD_PASSWORD from .env).
cd "$(dirname "$0")"; PATH=/opt/podman/bin:/opt/homebrew/bin:/usr/local/bin:$PATH; mkdir -p logs
exec python3 -I dashboard/app.py
