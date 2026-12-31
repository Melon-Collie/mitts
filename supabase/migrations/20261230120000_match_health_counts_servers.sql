-- match_health reads the machine that simulated a match from its 'host' row. A
-- dedicated server files that row as 'server' (NetworkSessionReporter), so the
-- host_* columns take either, and server_rows says which kind of match it was.
-- Dropped and recreated, since `create or replace view` can only append columns.
drop view if exists public.match_health;

create view public.match_health as
select
    game_id,
    min(created_at)                                        as started_at,
    max(game_version)                                      as game_version,
    count(*) filter (where role in ('host', 'server'))                  as host_rows,
    count(*) filter (where role = 'server')                as server_rows,
    count(*) filter (where role = 'client')                as client_rows,
    max(duration_sec)                                      as duration_sec,
    sum(felt_lag_count)                                    as felt_lag_total,
    count(*) filter (where end_reason is distinct from 'completed') as abnormal_ends,
    min(sim_rate_min)           filter (where role in ('host', 'server')) as host_sim_rate_min,
    max(worst_stall_ms)         filter (where role in ('host', 'server')) as host_worst_stall_ms,
    max(starvations_peak)       filter (where role in ('host', 'server')) as host_starvations_peak,
    max(broadcast_gap_p95_peak) filter (where role in ('host', 'server')) as host_broadcast_gap_p95,
    max(rtt_avg)                filter (where role = 'client') as worst_client_rtt_avg,
    max(loss_avg)               filter (where role = 'client') as worst_client_loss_avg,
    max(reconcile_avg)          filter (where role = 'client') as worst_client_reconcile_avg,
    min(reconcile_match_min)    filter (where role = 'client') as worst_client_recon_match_min,
    max(guessing_ahead_pct_avg) filter (where role = 'client') as worst_client_extrap_pct_avg,
    max(puck_hard_snaps_total)  filter (where role = 'client') as worst_client_hard_snaps,
    max(blade_jumps_total)      filter (where role = 'client') as worst_client_blade_jumps,
    min(buffer_skater_min)      filter (where role = 'client') as worst_client_buffer_min,
    sum(auto_marker_count)                                     as auto_marker_total,
    max(delay_spread_peak)      filter (where role = 'client') as worst_client_delay_spread,
    max(clock_correction_peak)  filter (where role = 'client') as worst_client_clock_correction,
    max(pickup_claims_total)         filter (where role in ('host', 'server')) as host_pickup_claims,
    max(pickup_claim_misses_total)   filter (where role in ('host', 'server')) as host_pickup_claim_misses,
    max(pickup_claim_deflects_total) filter (where role in ('host', 'server')) as host_pickup_claim_deflects,
    max(poke_claims_total)             filter (where role in ('host', 'server')) as host_poke_claims,
    max(poke_claim_misses_total)       filter (where role in ('host', 'server')) as host_poke_claim_misses,
    max(stick_lift_claims_total)       filter (where role in ('host', 'server')) as host_stick_lift_claims,
    max(stick_lift_claim_misses_total) filter (where role in ('host', 'server')) as host_stick_lift_claim_misses,
    max(claim_stamp_rejects_total)     filter (where role in ('host', 'server')) as host_claim_stamp_rejects
from public.network_session_health
where game_id is not null
group by game_id;

-- As 20260727181500 left it: the caller's own rights, so telemetry stays unread
-- by the publishable key.
alter view public.match_health set (security_invoker = true);
revoke all on public.match_health from anon, authenticated;
