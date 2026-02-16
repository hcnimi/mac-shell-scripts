#!/bin/bash

# Start SSH tunnel with nohup in background
nohup ssh -i /Users/hnimitanakit/.ssh/hmac -N -L 18790:127.0.0.1:18789 hubert@192.168.50.206 > /tmp/ssh-tunnel.log 2>&1 &
SSH_PID=$!

# Wait for tunnel to establish
sleep 2

# Start openclaw with nohup
nohup openclaw node run --host 127.0.0.1 --port 18790 --display-name "Work Laptop" > /tmp/openclaw.log 2>&1 &
OPENCLAW_PID=$!

echo "SSH tunnel started with PID: $SSH_PID (logs: /tmp/ssh-tunnel.log)"
echo "OpenClaw started with PID: $OPENCLAW_PID (logs: /tmp/openclaw.log)"
echo "To stop: kill $SSH_PID $OPENCLAW_PID"
