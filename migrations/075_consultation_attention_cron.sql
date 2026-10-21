-- MANUAL: run AFTER deploying the backend with /jobs/bookings/due.
-- Reuse the existing protected job's URL/secret without printing either.
do $$
declare v_command text;
begin
  select command into v_command from cron.job where jobname='bookings-expiry' and active;
  if v_command is null or position('/jobs/bookings/expiry' in v_command)=0 then
    raise exception 'Existing bookings-expiry job missing or endpoint differs; configure a protected /jobs/bookings/due job manually';
  end if;
  perform cron.schedule('bookings-due','* * * * *',replace(v_command,'/jobs/bookings/expiry','/jobs/bookings/due'));
end $$;
select jobname,schedule,active from cron.job where jobname='bookings-due';
