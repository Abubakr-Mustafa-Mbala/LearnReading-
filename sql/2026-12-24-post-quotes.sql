-- posts can quote: someone's words, another post, or a comment
alter table public.posts add column if not exists quote jsonb;
alter table public.posts drop constraint if exists posts_quote_ok;
alter table public.posts add constraint posts_quote_ok check (quote is null or (jsonb_typeof(quote) = 'object' and length(quote::text) < 12000));
