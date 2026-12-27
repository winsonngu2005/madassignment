import { useLiveRefresh } from '../api/updates';
import { useCallback, useEffect, useMemo, useState } from 'react';
import type { EChartsOption } from 'echarts';
import { USE_MOCK } from '../api';
import { useWorkspace } from '../api/workspace';
import Chart from '../components/Chart';
import AnimatedNumber from '../components/AnimatedNumber';
import SlidingTabs from '../components/SlidingTabs';
import TicketDistribution from '../components/TicketDistribution';
import { reportTrend, TREND_DAYS } from '../api/stats';
import type { Stats, StatsTrendPoint } from '../models';
import { useNavigate } from 'react-router-dom';

const CAT_COLORS: Record<string, string> = {
  lighting: '#f59e0b',
  garbage: '#10b981',
  facility: '#3b82f6',
  noise: '#ef4444',
  leak_plumbing_electrical: '#805ad5',
  cleaning: '#0891b2',
  masonry: '#c05691',
  others: '#738299',
};
const colorOf = (code: string) => CAT_COLORS[code] ?? '#6366f1';

export default function StatisticsPage() {
  const { api, sandbox, unassigned, pendingRequests } = useWorkspace();

  const navigate = useNavigate();
  const [stats, setStats] = useState<Stats | null>(null);
  const [error, setError] = useState('');

  const refresh = useCallback(async () => {
    try {
      setStats(await api.getStats());
      setError('');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to load statistics.');
    }
  }, [api]);
  useEffect(() => { void refresh(); }, [refresh]);
  useLiveRefresh(refresh);

  const printReport = () => {
    window.print();
  };

  const [days, setDays] = useState<number>(14);
  const [history, setHistory] = useState<StatsTrendPoint[] | null>(null);
  const [historyError, setHistoryError] = useState('');
  const needsHistory = !!stats && stats.trend.length < days;
  useEffect(() => {
    if (!needsHistory || !stats || history) return;
    // Older servers return only 14 days. Never pad unavailable dates with zeroes.
    let active = true;
    setHistoryError('');
    api.listTickets({}).then(tickets => {
      if (!active) return;
      if (tickets.length !== stats.summary.total) {
        setHistoryError('The full ticket history is unavailable. Try a shorter range.');
        return;
      }
      setHistory(reportTrend(tickets));
    }).catch(() => {
      if (active) setHistoryError('Could not load the full ticket history. Try a shorter range.');
    });
    return () => { active = false; };
  }, [api, stats, history, needsHistory]);

  const trend = useMemo(() => {
    const points = needsHistory ? history : stats?.trend;
    return points?.slice(-days) ?? [];
  }, [days, stats, history, needsHistory]);
  const totalReports = trend.reduce((total, point) => total + point.count, 0);
  const trendOption = useMemo<EChartsOption>(() => ({
    grid: { left: 12, right: 22, top: 22, bottom: 12, containLabel: true },
    xAxis: {
      type: 'category',
      data: trend.map(p => p.date),
      axisLabel: {
        formatter: (date: string) => date.slice(5).replace('-', '/'),
        hideOverlap: true,
        margin: 12,
      },
    },
    yAxis: { type: 'value', minInterval: 1 },
    tooltip: { trigger: 'axis', confine: true },
    series: [{
      name: 'Reports', type: 'line', smooth: false,
      showSymbol: days <= 30,
      symbolSize: 7,
      data: trend.map(p => p.count),
      areaStyle: { opacity: 0.12 },
      itemStyle: { color: '#2563eb' },
    }],
  }), [days, trend]);

  const [hidden, setHidden] = useState<string[]>([]);
  const pieOption = useMemo<EChartsOption>(() => {
    if (!stats) return {};
    return {
      tooltip: { trigger: 'item', confine: true, formatter: '{b} · {c} ({d}%)' },
      series: [
        {
          type: 'pie',
          radius: ['58%', '91%'],
          stillShowZeroSum: false,
          itemStyle: { borderRadius: 6 },
          label: { show: false },
          labelLine: { show: false },
          data: stats.categories.filter(c => c.count > 0 && !hidden.includes(c.code)).map((c) => ({
            name: c.name,
            value: c.count,
            itemStyle: { color: colorOf(c.code) },
          })),
        },
      ],
    };
  }, [stats, hidden]);

  const avgOption = useMemo<EChartsOption>(() => {
    if (!stats) return {};
    return {
      // Reserve the wrapped label width and margin even when ECharts measures a shorter line.
      grid: { left: 130, right: 52, top: 6, bottom: 30 },
      xAxis: { type: 'value', splitNumber: 3, axisLabel: { formatter: '{value} h', hideOverlap: true } },
      yAxis: {
        type: 'category',
        inverse: true,
        data: stats.avg_hours.map(c => c.name),
        axisLabel: { interval: 0, width: 112, overflow: 'break', lineHeight: 15, margin: 10 },
        axisTick: { show: false },
        axisLine: { show: false },
      },
      tooltip: { trigger: 'axis', confine: true },
      series: [
        {
          type: 'bar',
          barMaxWidth: 20,
          data: stats.avg_hours.map((c) => ({
            value: c.avg_hours ?? 0,
            itemStyle: { color: colorOf(c.code) },
          })),
          label: {
            show: true,
            position: 'right',
            formatter: p => stats.avg_hours[p.dataIndex].avg_hours == null ? '—' : `${p.value} h`,
          },
        },
      ],
    };
  }, [stats]);

  if (error) return <div className="err-box">{error}</div>;
  if (!stats) return <div className="spinner" role="status">Loading statistics…</div>;

  const s = stats.summary;
  const visibleCount = stats.categories.reduce((sum, c) => hidden.includes(c.code) ? sum : sum + c.count, 0);

  return (
    <>
      <div className="page-head dashboard-heading">
        <div className="left">
          <h1>
            Admin Dashboard
            <span className="mock-flag">{sandbox || USE_MOCK ? 'MOCK DATA' : 'LIVE DATA'}</span>
          </h1>
        </div>
        <div className="actions">
          <button className="btn btn--ghost" onClick={printReport} title="Print the statistics report">
            <i className="fa-solid fa-print" aria-hidden="true" />
            Print
          </button>
        </div>
      </div>

      <div className="work-links">
        <button className="btn btn--ghost" onClick={() => navigate('/tickets?scope=unassigned')}><i className="fa-solid fa-user-plus" /> Unassigned ({unassigned})</button>
        <button className="btn btn--ghost" onClick={() => navigate('/requests')}><i className="fa-regular fa-bell" /> Pending requests ({pendingRequests})</button>
        <button className="btn btn--ghost" onClick={() => navigate('/tickets?tab=closed')}>Rejected &amp; cancelled ({s.rejected + s.cancelled})</button>
      </div>
      <div className="kpi-grid">
        <button className="kpi dashboard-shortcut" onClick={() => navigate('/tickets')}>
          <div className="n"><AnimatedNumber value={s.total} /></div>
          <div className="l"><i className="fa-solid fa-inbox" aria-hidden="true" /> Total tickets</div>
          <b className="dashboard-prompt">View Total tickets →</b>
        </button>
        <button className="kpi kpi--warn dashboard-shortcut" onClick={() => navigate('/tickets?status=pending')}>
          <div className="n"><AnimatedNumber value={s.pending} /></div>
          <div className="l"><i className="fa-solid fa-hourglass-half" aria-hidden="true" /> Pending</div>
          <b className="dashboard-prompt">View Pending tickets →</b>
        </button>
        <button className="kpi dashboard-shortcut" onClick={() => navigate('/tickets?status=in_progress')}>
          <div className="n"><AnimatedNumber value={s.in_progress} /></div>
          <div className="l"><i className="fa-solid fa-gears" aria-hidden="true" /> In progress</div>
          <b className="dashboard-prompt">View In Progress tickets →</b>
        </button>
        <button className="kpi kpi--ok dashboard-shortcut" onClick={() => navigate('/tickets?tab=completed')}>
          <div className="n"><AnimatedNumber value={s.completed} /></div>
          <div className="l"><i className="fa-solid fa-circle-check" aria-hidden="true" /> Completed</div>
          <b className="dashboard-prompt">View Completed tickets →</b>
        </button>
        <button className="kpi kpi--danger dashboard-shortcut" onClick={() => navigate('/tickets?due=overdue')}>
          <div className="n"><AnimatedNumber value={s.overdue} /></div>
          <div className="l"><i className="fa-solid fa-triangle-exclamation" aria-hidden="true" /> Overdue</div>
          <b className="dashboard-prompt">View Overdue tickets →</b>
        </button>
        <button className="kpi dashboard-shortcut" onClick={() => navigate('/tickets?status=accepted')}>
          <div className="n"><AnimatedNumber value={s.accepted} /></div>
          <div className="l"><i className="fa-solid fa-user-check" aria-hidden="true" /> Accepted</div>
          <b className="dashboard-prompt">View Accepted tickets →</b>
        </button>
        <div className="kpi">
          <div className="n">{s.avg_hours_all == null ? '—' : <AnimatedNumber value={s.avg_hours_all} precision={1} />}</div>
          <div className="l"><i className="fa-solid fa-clock" aria-hidden="true" /> Avg handling time (h)</div>
        </div>
        <div className="kpi">
          <div className="n">{s.avg_stars == null ? '—' : <AnimatedNumber value={s.avg_stars} precision={1} />} {s.avg_stars ? '/ 5' : ''}</div>
          <div className="l"><i className="fa-solid fa-star" aria-hidden="true" /> Avg resident rating</div>
        </div>
      </div>

      <div className="card chart-card">
        <div className="trend-header">
          <div>
            <h2>Tickets reported</h2>
            <div className="trend-summary" aria-live="polite">
              {trend.length > 0 && <>{totalReports} {totalReports === 1 ? 'report' : 'reports'} · {trend[0].date} – {trend[trend.length - 1].date}</>}
            </div>
          </div>
          <SlidingTabs className="trend-ranges" label="Report date range">
            {TREND_DAYS.map(range => (
              <button key={range} type="button" aria-pressed={days === range}
                onClick={() => setDays(range)}>{range} days</button>
            ))}
          </SlidingTabs>
        </div>
        {needsHistory && !history ? (
          historyError ? <div className="err-box" role="alert">{historyError}</div>
            : <div className="spinner" role="status">Loading report history…</div>
        ) : totalReports === 0 ? (
          <div className="trend-empty">
            <i className="fa-regular fa-calendar" aria-hidden="true" />
            <strong>No tickets reported in the last {days} days</strong>
            {days < 90 && <button type="button" className="btn btn--ghost" onClick={() => setDays(90)}>Show last 90 days</button>}
          </div>
        ) : <Chart option={trendOption} height={290} />}
      </div>

      <TicketDistribution points={stats.locations ?? []} />

      <div className="category-charts">
        <div className="card chart-card" style={{ marginTop: 0 }}>
          <h2>Share by category</h2>
          <div className="category-ring">
            <Chart option={pieOption} height={192} />
            <div className="category-total"><strong>{visibleCount}</strong>{visibleCount === 1 ? 'ticket' : 'tickets'}</div>
          </div>
          <div className="category-legend" role="group" aria-label="Visible ticket categories">
            {stats.categories.map(c => (
              <button type="button" key={c.code} aria-pressed={!hidden.includes(c.code)}
                onClick={() => setHidden(prev => prev.includes(c.code) ? prev.filter(code => code !== c.code) : [...prev, c.code])}>
                <span style={{ backgroundColor: colorOf(c.code) }} />
                <span>{c.name}</span>
                <strong>{c.count}</strong>
              </button>
            ))}
          </div>
        </div>
        <div className="card chart-card" style={{ marginTop: 0 }}>
          <h2>Average handling time by category (accepted → completed)</h2>
          <Chart option={avgOption} height={Math.max(350, stats.avg_hours.length * 45 + 30)} />
        </div>
      </div>
    </>
  );
}
