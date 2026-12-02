-- Tooling self-claim: atomic, first click wins
create or replace function pt_claim_tooling(p_token uuid, p_id text, p_name text, p_open text, p_log jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users; cur text; n int;
begin
  u := pt_me(p_token);
  if not pt_has(u,'member') or coalesce(u.data->>'team','') <> p_name then raise exception 'NO_PERMISSION'; end if;
  update pt_jobs set data = data || jsonb_build_object('tooling', p_name, 'toolClaimedAt', p_log->>'at', 'toolClaimedBy', u.code,
           'log', coalesce(data->'log','[]'::jsonb) || jsonb_build_array(p_log)),
         updated_at = clock_timestamp(), updated_by = u.code
   where id = p_id and data->>'tooling' = p_open;
  get diagnostics n = row_count;
  if n = 0 then
    select data->>'tooling' into cur from pt_jobs where id = p_id;
    return jsonb_build_object('error', 'งานนี้มีคนรับไปแล้ว (' || coalesce(cur,'–') || ')');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function pt_claim_tooling(uuid, text, text, text, jsonb) from public;
grant execute on function pt_claim_tooling(uuid, text, text, text, jsonb) to anon, authenticated;
