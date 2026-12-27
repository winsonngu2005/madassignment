import { useConfirmation } from '../components/Confirmation';
import { useLiveRefresh } from '../api/updates';
import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react';
import { USE_MOCK } from '../api';
import { useWorkspace } from '../api/workspace';
import { useAuth } from '../auth';
import Modal from '../components/Modal';
import Dropdown from '../components/Dropdown';
import SlidingTabs from '../components/SlidingTabs';
import type { CommunityFeed, CommunityPost as Post } from '../models';
import { displayTime, toast, withProgress } from '../util';

const REPORT_CATEGORIES: Record<string, string> = {
  spam: 'Spam',
  harassment: 'Harassment',
  inappropriate: 'Inappropriate content',
  personal_information: 'Personal information',
  other: 'Other',
};

const COMMUNITY_TABS = {
  forum: 'Forum',
  reported: 'Reported content',
  notices: 'Published notices',
} as const;
type CommunityTab = keyof typeof COMMUNITY_TABS;
const FORUM_TOPIC_OPTIONS = [
  { value: '', label: 'All topics' },
  ...['General', 'Safety', 'Lost and found', 'Suggestion'].map(topic => ({ value: topic, label: topic })),
];
const FORUM_TIME_OPTIONS = [
  { value: 0, label: 'All time' },
  { value: 1, label: 'Today' },
  { value: 7, label: 'Last 7 days' },
  { value: 30, label: 'Last 30 days' },
];
const MALAYSIA_OFFSET_MS = 8 * 60 * 60 * 1000;

function utcPostTime(createdAt: string) {
  const timestamp = createdAt.replace(' ', 'T');
  return /(?:z|[+-]\d{2}:?\d{2})$/i.test(timestamp) ? timestamp : timestamp + 'Z';
}

function forumCutoff(days: number) {
  const today = new Date(Date.now() + MALAYSIA_OFFSET_MS);
  return Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate() - days + 1) - MALAYSIA_OFFSET_MS;
}

function PostByline({ post }: { post: Post }) {
  const utc = utcPostTime(post.created_at);
  return (
    <div className="community-byline">
      <span>{post.name}</span>
      <span aria-hidden="true">·</span>
      <time dateTime={utc}>{displayTime(utc)}</time>
    </div>
  );
}
export default function CommunityPage(){
  const { api, sandbox } = useWorkspace();
  const { isAdmin } = useAuth();
  const [ask, confirmation] = useConfirmation();
  const [{ notices, reports, forum }, setFeed] = useState<CommunityFeed>({ notices: [], reports: [], forum: [] });
  const [tab, setTab] = useState<CommunityTab>('forum');
  const [forumQuery, setForumQuery] = useState('');
  const [forumTopic, setForumTopic] = useState('');
  const [forumDays, setForumDays] = useState(0);
  const [forumOrder, setForumOrder] = useState<'latest' | 'hot'>('latest');
  const forumSearch = useRef<HTMLInputElement>(null);
  const [replyThreadId, setReplyThreadId] = useState<number | null>(null);
  const [replyBody, setReplyBody] = useState('');
  const [reportedPostId, setReportedPostId] = useState<number | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy,setBusy] = useState(false);
  const [error,setError] = useState('');
  const [composing, setComposing] = useState(false);
  const [noticeError, setNoticeError] = useState('');
  const load = useCallback(async () => {
    try {
      setFeed(await api.getCommunity(isAdmin));
      setError('');
    } finally {
      setLoading(false);
    }
  }, [api, isAdmin]);
  useEffect(() => { void load().catch(e => setError(e.message)); }, [load]);
  useLiveRefresh(() => load().catch(e => setError(e.message)), busy || composing || !!confirmation);
  async function save(change: () => Promise<void>, onSaved?: () => void){
    setBusy(true);
    setError('');
    try {
      await withProgress(change());
      onSaved?.();
      await load().catch(() => setError('Changes were saved, but the list could not be refreshed.'));
      return true;
    } catch(e){
      const message = e instanceof Error ? e.message : 'Please retry.';
      if (onSaved) setNoticeError(message);
      else setError(message);
      return false;
    }
    finally{setBusy(false);}
  }

  async function sendReply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const body = replyBody.trim();
    if (busy || confirmation || replyThreadId === null || !body) return;
    if (await save(() => api.replyToDiscussion(replyThreadId, body))) {
      setReplyBody('');
      toast('Reply posted.');
    }
  }

  async function publishNotice(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy || confirmation) return;
    setNoticeError('');
    const fields = new FormData(event.currentTarget);
    const title = String(fields.get('title') ?? '').trim();
    const body = String(fields.get('body') ?? '').trim();
    if (!title || !body) {
      setNoticeError('Enter a title and message.');
      return;
    }
    const confirmed = await ask({
      title: 'Publish notice?',
      subject: title,
      detail: sandbox || USE_MOCK
        ? 'This notice will appear in this demo workspace.'
        : 'All residents will be able to read this notice.',
      action: 'Publish',
    });
    if (confirmed) await save(() => api.publishNotice(title, body), () => {
      setComposing(false);
      setTab('notices');
      toast('Notice published.');
    });
  }

  const replies = new Map<number, Post[]>();
  for (const post of forum) {
    if (post.parent == null) continue;
    const thread = replies.get(post.parent) ?? [];
    thread.push(post);
    replies.set(post.parent, thread);
  }

  async function hidePost(post: Post, notice: boolean) {
    const reason = await ask({
      title: notice ? 'Withdraw notice?' : 'Hide content?',
      subject: post.title || 'Reply by ' + post.name,
      detail: notice ? 'Residents will no longer see this notice.' :
        post.parent == null ? 'Residents will no longer see this discussion or its replies.' :
          'Residents will no longer see this reply.',
      action: notice ? 'Withdraw' : 'Hide', tone: 'danger', requireReason: true,
    });
    if (reason?.trim()) void save(() => api.hideCommunityPost(post.id, notice, reason));
  }

  async function dismissReports(post: Post) {
    if (busy || confirmation) return;
    const confirmed = await ask({
      title: 'Mark reports as no action needed?',
      subject: post.title || 'Reply by ' + post.name,
      detail: 'This clears the pending reports for this item. Residents will still be able to see the content.',
      action: 'No action needed',
    });
    if (confirmed && await save(() => api.dismissCommunityReports(post.id))) {
      setReportedPostId(null);
      toast('Reports cleared. Content remains visible.');
    }
  }

  const posts = tab === 'notices' ? notices : tab === 'reported' ? reports : forum.filter(post => post.parent == null);
  const term = forumQuery.trim().toLowerCase();
  const cutoff = forumDays ? forumCutoff(forumDays) : null;
  const forumFiltered = tab === 'forum' && (term !== '' || forumTopic !== '' || cutoff !== null);
  const shownPosts = forumFiltered ? posts.filter(post =>
    (!forumTopic || post.topic === forumTopic) &&
    (cutoff === null || Date.parse(utcPostTime(post.created_at)) >= cutoff) &&
    [post.title, post.body, post.name].some(value => value.toLowerCase().includes(term))
  ) : posts;
  if (tab === 'forum' && forumOrder === 'hot') {
    const score = (post: Post) => (Number(post.likes) || 0) + (replies.get(post.id)?.length ?? 0);
    const postedAt = (post: Post) => Date.parse(utcPostTime(post.created_at)) || 0;
    shownPosts.sort((a, b) => score(b) - score(a) || postedAt(b) - postedAt(a) || b.id - a.id);
  }
  const replyThread = forum.find(post => post.id === replyThreadId && post.parent == null);
  const selectedReplies = replyThread ? (replies.get(replyThread.id) ?? []).slice().reverse() : [];
  const reportedPost = reports.find(post => post.id === reportedPostId);
  const residentReports = reportedPost?.reports ?? [];

  return <>
    {composing && <Modal busy={busy} title="New notice" onClose={() => setComposing(false)}>
      <form onSubmit={publishNotice}>
        {noticeError && <div className="err-box" role="alert">{noticeError}</div>}
        <label className="field">
          <span className="lbl">Title</span>
          <input type="text" name="title" maxLength={140} required autoFocus disabled={busy} />
        </label>
        <label className="field">
          <span className="lbl">Message</span>
          <textarea rows={4} name="body" maxLength={3000} required disabled={busy} />
        </label>
        <div className="modal-actions">
          <button type="submit" className="btn btn--primary" disabled={busy}>Publish notice</button>
        </div>
      </form>
    </Modal>}
    {replyThreadId !== null && <Modal busy={busy} title="Replies" className="community-detail-modal"
      headingDetails={replyThread && <>
        <span aria-hidden="true">·</span>
        <strong className="community-thread-title">{replyThread.title}</strong>
        <span className="badge badge--accepted">
          {selectedReplies.length} {selectedReplies.length === 1 ? 'reply' : 'replies'}
        </span>
      </>}
      closeLabel="Close replies" onClose={() => setReplyThreadId(null)}>
      <div className="community-replies-dialog">
        {error && <div className="err-box" role="alert">{error}</div>}
        {replyThread ? <>
          {selectedReplies.length === 0 && <p className="muted">No replies to show.</p>}
          {selectedReplies.length > 0 && <div className="community-replies-dialog__list">
            {selectedReplies.map(reply => (
              <article className="community-reply" key={reply.id}>
                <div>
                  <PostByline post={reply} />
                  <p>{reply.body}</p>
                </div>
                {isAdmin && <button className="btn btn--ghost btn--sm community-hide" disabled={busy} onClick={() => void hidePost(reply, false)}>
                  Hide reply
                </button>}
              </article>
            ))}
          </div>}
          <form onSubmit={sendReply}>
            <label className="field">
              <span className="lbl">Your reply</span>
              <textarea rows={3} maxLength={3000} required disabled={busy}
                value={replyBody} onChange={event => setReplyBody(event.target.value)} />
            </label>
            <div className="modal-actions">
              <button type="submit" className="btn btn--primary" disabled={busy || !replyBody.trim()}>Send reply</button>
            </div>
          </form>
        </> : <p className="muted">This discussion is no longer available.</p>}
      </div>
    </Modal>}
    {reportedPostId !== null && <Modal busy={busy} title="Resident reports" className="community-detail-modal"
      closeLabel="Close resident reports" onClose={() => setReportedPostId(null)}>
      {error && <div className="err-box" role="alert">{error}</div>}
      {reportedPost && <div className="community-post__heading">
        <h3>{reportedPost.title || 'Reply by ' + reportedPost.name}</h3>
        <span className="badge badge--accepted">
          {residentReports.length} {residentReports.length === 1 ? 'report' : 'reports'}
        </span>
      </div>}
      {residentReports.length ? <ul className="community-report-reasons">
        {residentReports.map((report, index) => <li key={index}>
          <strong>{REPORT_CATEGORIES[report.category ?? ''] ?? 'Category not specified'}</strong>
          <p>{report.description || 'No description provided.'}</p>
        </li>)}
      </ul> : <p className="muted">No resident report details are available.</p>}
      {reportedPost && <div className="modal-actions">
        <button type="button" className="btn btn--ghost" disabled={busy} onClick={() => void dismissReports(reportedPost)}>
          No action needed
        </button>
      </div>}
    </Modal>}
    {confirmation}
    <div className="page-head">
      <div className="left"><h1>Community</h1></div>
      {isAdmin && <button className="btn btn--primary" disabled={busy} onClick={() => {
        setNoticeError('');
        setComposing(true);
      }}>
        <i className="fa-solid fa-plus" aria-hidden="true" /> New notice
      </button>}
    </div>
    {error && replyThreadId === null && reportedPostId === null && <div className="err-box" role="alert">{error}</div>}
    <section className="card community-board" aria-label={COMMUNITY_TABS[tab]}>
      {isAdmin && <SlidingTabs className="queue-tabs" label="Community sections">
        {(Object.keys(COMMUNITY_TABS) as CommunityTab[]).map(key => (
          <button key={key} type="button" aria-pressed={tab === key} onClick={() => setTab(key)}>
            {COMMUNITY_TABS[key]}
          </button>
        ))}
      </SlidingTabs>}
      {tab === 'forum' && (
        <div className="community-tools">
          <div className="search-wrap">
            <input ref={forumSearch} type="text" aria-label="Search discussions"
              placeholder="Search by title, message or author"
              value={forumQuery} onChange={event => setForumQuery(event.target.value)} />
            {forumQuery && (
              <button type="button" className="search-clear" aria-label="Clear search" title="Clear search"
                onClick={() => {
                  setForumQuery('');
                  forumSearch.current?.focus();
                }}>
                <i className="fa-solid fa-xmark" aria-hidden="true" />
              </button>
            )}
          </div>
          <Dropdown ariaLabel="Filter discussions by topic" value={forumTopic}
            options={FORUM_TOPIC_OPTIONS} onChange={setForumTopic} />
          <Dropdown ariaLabel="Filter discussions by time" value={forumDays}
            options={FORUM_TIME_OPTIONS} onChange={setForumDays} />
          <SlidingTabs className="subnav" label="Discussion sort order">
            <button type="button" className="subnav__btn" aria-pressed={forumOrder === 'latest'}
              onClick={() => setForumOrder('latest')}>Latest</button>
            <button type="button" className="subnav__btn" aria-pressed={forumOrder === 'hot'}
              onClick={() => setForumOrder('hot')}>Hot</button>
          </SlidingTabs>
        </div>
      )}
      {loading && <p className="muted" role="status">Loading community…</p>}
      {!loading && !shownPosts.length && !error && (
        <div className="muted">
          <p>{forumFiltered ? 'No discussions match your search or filters.'
            : tab === 'notices' ? 'No notices published.'
            : tab === 'reported' ? 'No reports to review.' : 'No discussions yet.'}</p>
          {forumFiltered && <button type="button" className="btn btn--ghost btn--sm"
            onClick={() => { setForumQuery(''); setForumTopic(''); setForumDays(0); }}>Reset filters</button>}
        </div>
      )}
      {shownPosts.map(post => {
        const replyCount = replies.get(post.id)?.length ?? 0;
        return (
          <article className="community-post" key={post.id}>
            <header className="community-post__header">
              <span className="community-post__avatar" aria-hidden="true">
                {Array.from(post.name.trim())[0]?.toLocaleUpperCase() || '?'}
              </span>
              <div className="community-post__identity">
                <div className="community-post__title">
                  <h3>{post.title || 'Reply'}</h3>
                  {post.topic && tab === 'forum' && <span className="badge badge--accepted">{post.topic}</span>}
                </div>
                <PostByline post={post} />
              </div>
            </header>
            <p className="community-post__body">{post.body}</p>
            {tab === 'reported' && post.parent != null && <details className="community-expand">
              <summary><i className="fa-solid fa-chevron-right" aria-hidden="true" /> Original discussion</summary>
              <div className="community-expand__body">
                {post.parent_title ? <><strong>{post.parent_title}</strong><p>{post.parent_body}</p></> :
                  <p>The original discussion is unavailable.</p>}
              </div>
            </details>}
            <footer className="community-post__actions">
              {tab === 'reported' && !!post.reports?.length && <button type="button"
                className="btn btn--ghost btn--sm" aria-haspopup="dialog" disabled={busy}
                onClick={() => setReportedPostId(post.id)}>
                <i className="fa-regular fa-flag" aria-hidden="true" />
                Resident reports <span className="badge badge--accepted">{post.reports.length}</span>
              </button>}
              {tab === 'reported' && <button type="button" className="btn btn--ghost btn--sm" disabled={busy}
                onClick={() => void dismissReports(post)}>
                <i className="fa-solid fa-check" aria-hidden="true" /> No action needed
              </button>}
              {tab === 'forum' && (
                <button type="button" className="btn btn--ghost btn--sm"
                  aria-haspopup="dialog" disabled={busy} onClick={() => {
                    setError('');
                    setReplyBody('');
                    setReplyThreadId(post.id);
                  }}>
                  <i className="fa-regular fa-comment" aria-hidden="true" />
                  Replies <span className="badge badge--accepted">{replyCount}</span>
                </button>
              )}
              {isAdmin && <button type="button" className={`btn btn--sm community-moderation-action ${tab === 'notices' ? 'btn--ghost community-hide' : 'btn--danger'}`} disabled={busy}
                onClick={() => void hidePost(post, tab === 'notices')}>
                {tab === 'notices' && <i className="fa-regular fa-eye-slash" aria-hidden="true" />}
                {tab === 'notices' ? 'Withdraw' : 'Hide content'}
              </button>}
            </footer>
          </article>
        );
      })}
    </section>
  </>;
}
