#!/bin/bash
# Slurm prolog script
# Runs on compute nodes when a job starts
# Enables linger mode for the user to support XDG_RUNTIME_DIR

PROLOG_LOG="/var/log/slurm/prolog_debug.log"

mkdir -p /var/log/slurm
chmod 755 /var/log/slurm

echo "$(date): Job $SLURM_JOB_ID - User $SLURM_JOB_USER (UID $SLURM_JOB_UID) on $(hostname)" >> $PROLOG_LOG

# Enable linger mode for the user
echo "Running: loginctl enable-linger $SLURM_JOB_USER" >> $PROLOG_LOG
loginctl enable-linger $SLURM_JOB_USER >> $PROLOG_LOG 2>&1
LINGER_RC=$?
echo "Exit code: $LINGER_RC" >> $PROLOG_LOG

echo "Running: loginctl show-user $SLURM_JOB_USER" >> $PROLOG_LOG
loginctl show-user $SLURM_JOB_USER >> $PROLOG_LOG 2>&1
echo "Exit code: $?" >> $PROLOG_LOG

echo "Checking /run/user/$SLURM_JOB_UID:" >> $PROLOG_LOG
ls -la /run/user/$SLURM_JOB_UID >> $PROLOG_LOG 2>&1

sleep 1

if [ -d "/run/user/$SLURM_JOB_UID" ]; then
    echo "SUCCESS: /run/user/$SLURM_JOB_UID exists" >> $PROLOG_LOG
else
    echo "WARNING: /run/user/$SLURM_JOB_UID does not exist yet" >> $PROLOG_LOG
    su - $SLURM_JOB_USER -c "echo 'Triggering user session'" >> $PROLOG_LOG 2>&1
    sleep 1
    if [ -d "/run/user/$SLURM_JOB_UID" ]; then
        echo "SUCCESS after trigger: /run/user/$SLURM_JOB_UID now exists" >> $PROLOG_LOG
    else
        echo "ERROR: /run/user/$SLURM_JOB_UID still does not exist" >> $PROLOG_LOG
    fi
fi

exit 0
