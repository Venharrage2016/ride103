-- Enable Realtime for Chat Tables
begin;
  -- Remove existing if any to avoid duplicates
  alter publication supabase_realtime drop table if exists public.messages;
  alter publication supabase_realtime drop table if exists public.chat_rooms;
  alter publication supabase_realtime drop table if exists public.chat_participants;

  -- Add tables to the publication
  alter publication supabase_realtime add table public.messages;
  alter publication supabase_realtime add table public.chat_rooms;
  alter publication supabase_realtime add table public.chat_participants;
commit;
