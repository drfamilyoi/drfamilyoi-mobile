-- Run manually after deploying the backend endpoint. Copy the existing protected command without showing its secret.
do $$
declare
  v_command text;
begin
  select command into v_command from cron.job where jobname = 'plan-calls' and active;
  if v_command is null or strpos(v_command, '/jobs/plan-calls') = 0 then
    raise exception 'Configure an authenticated /jobs/pharmacist-duty job once per minute';
  end if;
  perform cron.schedule('pharmacist-duty', '* * * * *',
    replace(v_command, '/jobs/plan-calls', '/jobs/pharmacist-duty'));
end $$;

select jobname, schedule, active from cron.job where jobname = 'pharmacist-duty';
