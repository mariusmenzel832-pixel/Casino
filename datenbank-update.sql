-- ============================================================
-- Datenbank-Update 2: Kauf-Optionen, Ante, Linien, Vogel-Slot
-- Alles markieren, kopieren und im Supabase SQL Editor ausfuehren.
-- ============================================================

-- Alte Funktionsversionen entfernen
drop function if exists public.spin_candy(bigint);
drop function if exists public.spin_book(bigint);
drop function if exists public.spin_slot(text, bigint);
drop function if exists public.spin_fruit(bigint);
drop table if exists public.slots;

-- ===================== CANDY RUSH ===========================
create or replace function public.candy_pick()
returns int
language plpgsql
as $$
declare
  w int[] := array[24,22,20,18,12,8,5];
  r int := floor(random() * 109)::int;
  acc int := 0;
  j int;
begin
  for j in 1..7 loop
    acc := acc + w[j];
    if r < acc then return j; end if;
  end loop;
  return 7;
end;
$$;

-- p_mode: normal | ante | buy_fs | mult1 | mult2
create or replace function public.spin_candy(p_bet bigint, p_mode text default 'normal')
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  cost bigint;
  -- Preise (Vielfache des Einsatzes) und Scatter-Chancen
  price_fs int := 37;
  price_m1 int := 6;
  price_m2 int := 11;
  scat_base numeric := 0.008;
  scat_ante numeric := 0.0102;
  scat_p numeric;
  start_lv int := 0;
  base numeric[] := array[0.19,0.22,0.3,0.42,0.75,1.5,3.8];
  g int[];
  lv int[];
  rem boolean[];
  seen boolean[];
  ng int[];
  rounds jsonb := '[]'::jsonb;
  steps jsonb;
  wins jsonb;
  cells int[];
  nb int[];
  total numeric := 0;
  rtotal numeric;
  st numeric;
  m int;
  won boolean;
  is_free boolean := false;
  fs_left int := 0;
  fs_total int := 0;
  scat int;
  i int; t int; s int; c int; k int; n int; r int; cc int; w int;
  win bigint;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if p_bet not in (10,50,100,500) then raise exception 'Ungueltiger Einsatz'; end if;

  scat_p := scat_base;
  if p_mode = 'normal' then cost := p_bet;
  elsif p_mode = 'ante' then cost := p_bet * 6 / 5; scat_p := scat_ante;
  elsif p_mode = 'buy_fs' then cost := p_bet * price_fs; is_free := true; fs_left := 10; fs_total := 10;
  elsif p_mode = 'mult1' then cost := p_bet * price_m1; start_lv := 1;
  elsif p_mode = 'mult2' then cost := p_bet * price_m2; start_lv := 2;
  else raise exception 'Unbekannter Modus'; end if;

  select money into bal from public.profiles where id = uid for update;
  if bal is null or bal < cost then raise exception 'Nicht genug Guthaben'; end if;

  lv := array_fill(0, array[49]);

  loop
    -- Startfeld (8 = Geschenk-Scatter)
    g := array[]::int[];
    scat := 0;
    for i in 1..49 loop
      if random() < (case when is_free then scat_base else scat_p end) then
        g := g || 8;
        scat := scat + 1;
      else
        g := g || public.candy_pick();
      end if;
    end loop;

    if not is_free then lv := array_fill(start_lv, array[49]); end if;
    steps := '[]'::jsonb;
    rtotal := 0;

    for t in 1..40 loop
      seen := array_fill(false, array[49]);
      rem := array_fill(false, array[49]);
      wins := '[]'::jsonb;
      won := false;
      st := 0;

      for s in 1..49 loop
        if not seen[s] then
          seen[s] := true;
          if g[s] <> 8 then
            cells := array[s];
            k := 1;
            while k <= array_length(cells, 1) loop
              c := cells[k];
              k := k + 1;
              r := (c - 1) / 7;
              cc := (c - 1) % 7;
              nb := array[]::int[];
              if r > 0 then nb := nb || (c - 7); end if;
              if r < 6 then nb := nb || (c + 7); end if;
              if cc > 0 then nb := nb || (c - 1); end if;
              if cc < 6 then nb := nb || (c + 1); end if;
              foreach n in array nb loop
                if not seen[n] and g[n] = g[s] then
                  seen[n] := true;
                  cells := cells || n;
                end if;
              end loop;
            end loop;

            if array_length(cells, 1) >= 5 then
              won := true;
              m := 0;
              foreach c in array cells loop
                rem[c] := true;
                lv[c] := case when lv[c] = 0 then 1 else least(128, lv[c] * 2) end;
                if lv[c] >= 2 then m := m + lv[c]; end if;
              end loop;
              if m = 0 then m := 1; end if;
              st := st + base[g[s]] * (array_length(cells, 1) - 4) * m;
              wins := wins || jsonb_build_object('sym', g[s], 'cells', to_jsonb(cells), 'mult', m);
            end if;
          end if;
        end if;
      end loop;

      rtotal := rtotal + st;
      steps := steps || jsonb_build_object(
        'grid', to_jsonb(g), 'levels', to_jsonb(lv), 'wins', wins,
        'pay', floor(st * p_bet)::bigint
      );
      exit when not won;

      ng := g;
      for cc in 0..6 loop
        w := 6;
        for r in reverse 6..0 loop
          if not rem[r * 7 + cc + 1] then
            ng[w * 7 + cc + 1] := g[r * 7 + cc + 1];
            w := w - 1;
          end if;
        end loop;
        for r in reverse w..0 loop
          ng[r * 7 + cc + 1] := public.candy_pick();
        end loop;
      end loop;
      g := ng;
    end loop;

    total := total + rtotal;
    rounds := rounds || jsonb_build_object(
      'free', is_free, 'scatters', scat, 'steps', steps,
      'pay', floor(rtotal * p_bet)::bigint
    );

    if not is_free then
      if scat >= 3 then
        is_free := true;
        fs_left := 10;
        fs_total := 10;
        lv := array_fill(0, array[49]);
      else
        exit;
      end if;
    else
      fs_left := fs_left - 1;
      if scat >= 3 and fs_total < 40 then
        fs_left := fs_left + 5;
        fs_total := fs_total + 5;
      end if;
      exit when fs_left <= 0;
    end if;
  end loop;

  win := floor(least(total, 5000) * p_bet)::bigint;
  update public.profiles set money = money - cost + win where id = uid returning money into bal;

  return json_build_object('rounds', rounds, 'win', win, 'cost', cost, 'balance', bal);
end;
$$;

revoke all on function public.spin_candy(bigint, text) from public, anon;
grant execute on function public.spin_candy(bigint, text) to authenticated;

-- ===================== BOOK OF GOLD =========================
create or replace function public.book_pick()
returns int
language plpgsql
as $$
declare
  w int[] := array[20,20,18,16,14,10,8,6,4,4];
  r int := floor(random() * 120)::int;
  acc int := 0;
  j int;
begin
  for j in 1..10 loop
    acc := acc + w[j];
    if r < acc then return j; end if;
  end loop;
  return 10;
end;
$$;

drop function if exists public.book_eval(int[], int);

-- Linien auswerten (nur die ersten n_lines). Symbole 1..9, 10 = Buch (Wild).
create or replace function public.book_eval(g int[], excl int, n_lines int)
returns jsonb
language plpgsql
as $$
declare
  paylines int[] := array[
    [1,1,1,1,1],[0,0,0,0,0],[2,2,2,2,2],[0,1,2,1,0],[2,1,0,1,2],
    [0,0,1,2,2],[2,2,1,0,0],[1,2,2,2,1],[1,0,0,0,1],[0,1,1,1,0]];
  pt int[] := array[
    [0,0,3,12,46],[0,0,3,12,46],[0,0,6,23,86],[0,0,6,23,86],[0,0,12,46,172],
    [0,0,17,69,288],[0,0,23,115,460],[0,6,35,230,1150],[0,12,115,575,5750]];
  sums int := 0;
  wins jsonb := '[]'::jsonb;
  li int; c int; s int; x int; n int;
begin
  for li in 1..n_lines loop
    s := 0;
    for c in 0..4 loop
      x := g[c * 3 + paylines[li][c + 1] + 1];
      if x <> 10 then s := x; exit; end if;
    end loop;
    if s <> 0 and s <> excl then
      n := 0;
      for c in 0..4 loop
        x := g[c * 3 + paylines[li][c + 1] + 1];
        if x = s or x = 10 then n := n + 1; else exit; end if;
      end loop;
      if n >= 2 and pt[s][n] > 0 then
        sums := sums + pt[s][n];
        wins := wins || jsonb_build_object('line', li, 'sym', s, 'n', n, 'mult', pt[s][n]);
      end if;
    end if;
  end loop;
  return jsonb_build_object('sum', sums, 'wins', wins);
end;
$$;

-- p_linebet: 5,10,20,50,100  p_lines: 1..10  p_mode: normal | ante | buy
create or replace function public.spin_book(p_linebet bigint, p_lines int, p_mode text default 'normal')
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  cost bigint;
  total_bet bigint;
  price_buy int := 32;
  ante_q numeric := 0.0035;
  pt int[] := array[
    [0,0,3,12,46],[0,0,3,12,46],[0,0,6,23,86],[0,0,6,23,86],[0,0,12,46,172],
    [0,0,17,69,288],[0,0,23,115,460],[0,6,35,230,1150],[0,12,115,575,5750]];
  scat_pay int[] := array[0,0,2,20,200];
  g int[];
  eg int[];
  ev jsonb;
  rounds jsonb := '[]'::jsonb;
  exp_reels int[];
  total bigint := 0;
  rpay bigint;
  spay bigint;
  epay bigint;
  books int;
  sym int;
  fs_left int := 0;
  fs_total int := 0;
  i int; c int; x int;
  win bigint;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if p_linebet not in (5,10,20,50,100) then raise exception 'Ungueltiger Einsatz'; end if;
  if p_lines < 1 or p_lines > 10 then raise exception 'Ungueltige Linienzahl'; end if;

  total_bet := p_linebet * p_lines;
  if p_mode = 'normal' then cost := total_bet;
  elsif p_mode = 'ante' then cost := total_bet * 6 / 5;
  elsif p_mode = 'buy' then cost := total_bet * price_buy; fs_left := 10; fs_total := 10;
  else raise exception 'Unbekannter Modus'; end if;

  select money into bal from public.profiles where id = uid for update;
  if bal is null or bal < cost then raise exception 'Nicht genug Guthaben'; end if;

  -- Hauptspiel (entfaellt beim Kauf)
  if p_mode <> 'buy' then
    g := array[]::int[];
    books := 0;
    for i in 1..15 loop
      x := public.book_pick();
      if p_mode = 'ante' and x <> 10 and random() < ante_q then x := 10; end if;
      g := g || x;
      if x = 10 then books := books + 1; end if;
    end loop;

    ev := public.book_eval(g, 0, p_lines);
    spay := case when books >= 3 then scat_pay[least(books, 5)] * total_bet else 0 end;
    rpay := (ev->>'sum')::int * p_linebet + spay;
    total := rpay;
    rounds := rounds || jsonb_build_object(
      'free', false, 'grid', to_jsonb(g), 'wins', ev->'wins',
      'books', books, 'scatter_pay', spay, 'pay', rpay
    );
    if books >= 3 then fs_left := 10; fs_total := 10; end if;
  end if;

  -- Freispiele
  while fs_left > 0 loop
    fs_left := fs_left - 1;
    sym := 1 + floor(random() * 9)::int;

    g := array[]::int[];
    books := 0;
    for i in 1..15 loop
      x := public.book_pick();
      g := g || x;
      if x = 10 then books := books + 1; end if;
    end loop;

    spay := 0;
    if books >= 3 then
      spay := scat_pay[least(books, 5)] * total_bet;
      if fs_total < 40 then
        fs_left := fs_left + 10;
        fs_total := fs_total + 10;
      end if;
    end if;

    eg := g;
    exp_reels := array[]::int[];
    for c in 0..4 loop
      if g[c * 3 + 1] = sym or g[c * 3 + 2] = sym or g[c * 3 + 3] = sym then
        exp_reels := exp_reels || c;
        eg[c * 3 + 1] := sym;
        eg[c * 3 + 2] := sym;
        eg[c * 3 + 3] := sym;
      end if;
    end loop;

    epay := 0;
    if coalesce(array_length(exp_reels, 1), 0) >= 2 then
      epay := pt[sym][array_length(exp_reels, 1)] * total_bet;
    end if;

    ev := public.book_eval(eg, sym, p_lines);
    rpay := (ev->>'sum')::int * p_linebet + epay + spay;
    total := total + rpay;
    rounds := rounds || jsonb_build_object(
      'free', true, 'sym', sym, 'grid', to_jsonb(g), 'egrid', to_jsonb(eg),
      'exp_reels', to_jsonb(exp_reels), 'wins', ev->'wins',
      'books', books, 'scatter_pay', spay, 'exp_pay', epay, 'pay', rpay
    );
  end loop;

  win := least(total, 5000 * total_bet);
  update public.profiles set money = money - cost + win where id = uid returning money into bal;

  return json_build_object('rounds', rounds, 'win', win, 'cost', cost, 'total_bet', total_bet, 'balance', bal);
end;
$$;

revoke all on function public.spin_book(bigint, int, text) from public, anon;
grant execute on function public.spin_book(bigint, int, text) to authenticated;

-- ===================== GEM PARROTS (Vogel-Slot) =============
-- Symbole: 1..4 = Edelsteine (Rot, Blau, Gruen, Gelb), 5 = Bombe, 6 = Feder, 7 = Muenze
create or replace function public.pirots_pick(sp numeric)
returns int
language plpgsql
as $$
declare
  r numeric := random();
  b numeric := 0.014 * sp;
  f numeric := 0.014 * sp;
  c numeric := 0.02 * sp;
begin
  if r < b then return 5; end if;
  if r < b + f then return 6; end if;
  if r < b + f + c then return 7; end if;
  return 1 + floor(random() * 4)::int;
end;
$$;

create or replace function public.pirots_coin()
returns numeric
language plpgsql
as $$
declare r numeric := random();
begin
  if r < 0.55 then return 0.035; end if;
  if r < 0.80 then return 0.07; end if;
  if r < 0.93 then return 0.175; end if;
  if r < 0.985 then return 0.42; end if;
  return 1.75;
end;
$$;


-- Vogel-Kraefte: veraendert das Feld je nach Level-Ups (Rot=Feuer, Blau=Welle, Gruen=Wald, Gelb=Gold)
create or replace function public.pirots_apply(g0 int[], ups jsonb)
returns jsonb
language plpgsql
as $$
declare
  ng int[] := g0;
  powers jsonb := '[]'::jsonb;
  pcells int[];
  j int; i int; c int; color int; lv_new int; kk int; r0 int; c0 int; dr int; dc int;
begin
  for j in 0..jsonb_array_length(ups) - 1 loop
    color := (ups->j->>'color')::int;
    lv_new := (ups->j->>'level')::int;
    kk := lv_new - 1;
    pcells := array[]::int[];
    if color = 1 then
      for i in 1..kk loop
        r0 := floor(random() * 6)::int; c0 := floor(random() * 6)::int;
        pcells := pcells || array[r0*7+c0+1, r0*7+c0+2, (r0+1)*7+c0+1, (r0+1)*7+c0+2];
      end loop;
    elsif color = 2 then
      for i in 1..kk loop
        if i % 2 = 1 then
          r0 := floor(random() * 7)::int;
          for c0 in 0..6 loop pcells := pcells || (r0 * 7 + c0 + 1); end loop;
        else
          c0 := floor(random() * 7)::int;
          for r0 in 0..6 loop pcells := pcells || (r0 * 7 + c0 + 1); end loop;
        end if;
      end loop;
    elsif color = 3 then
      for i in 1..kk loop
        r0 := floor(random() * 5)::int; c0 := floor(random() * 5)::int;
        for dr in 0..2 loop
          for dc in 0..2 loop pcells := pcells || ((r0 + dr) * 7 + c0 + dc + 1); end loop;
        end loop;
      end loop;
    else
      for i in 1..(3 * kk) loop pcells := pcells || (1 + floor(random() * 49)::int); end loop;
    end if;
    foreach c in array pcells loop
      ng[c] := case color when 4 then 7 else color end;
    end loop;
    powers := powers || jsonb_build_object('color', color, 'level', lv_new, 'cells', to_jsonb(pcells),
      'to', case color when 4 then 7 else color end);
  end loop;
  return jsonb_build_object('grid', to_jsonb(ng), 'powers', powers);
end;
$$;

-- p_mode: normal | ante | boost
create or replace function public.spin_pirots(p_bet bigint, p_mode text default 'normal')
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  cost bigint;
  price_boost int := 4;
  ante_feathers int := 2;
  sp numeric := 1;
  base numeric[] := array[0.017,0.021,0.025,0.032];
  thr int[] := array[12,28,56];
  lvm numeric[] := array[1,2,3,5];
  f4 numeric := 3;
  g int[];
  ng int[];
  prog int[] := array[0,0,0,0];
  lvl int[] := array[1,1,1,1];
  seen boolean[];
  rem boolean[];
  steps jsonb := '[]'::jsonb;
  clusters jsonb;
  collected jsonb;
  ups jsonb;
  powers jsonb;
  res jsonb;
  intro jsonb := null;
  cl jsonb;
  cells int[];
  nb int[];
  blast int[];
  pcells int[];
  total numeric := 0;
  spay numeric;
  cpay numeric;
  cval numeric;
  color int;
  won boolean;
  i int; j int; t int; s int; c int; k int; n int; r int; cc int; w int;
  dr int; dc int; rr int; c2 int; b int; r0 int; c0 int; kk int; lv_new int;
  win bigint;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if p_bet not in (10,50,100,500) then raise exception 'Ungueltiger Einsatz'; end if;

  if p_mode = 'normal' then cost := p_bet;
  elsif p_mode = 'ante' then cost := p_bet * 6 / 5;
  elsif p_mode = 'boost' then
    cost := p_bet * price_boost;
    lvl := array[2,2,2,2];
    prog := array[thr[1],thr[1],thr[1],thr[1]];
  else raise exception 'Unbekannter Modus'; end if;

  select money into bal from public.profiles where id = uid for update;
  if bal is null or bal < cost then raise exception 'Nicht genug Guthaben'; end if;

  g := array[]::int[];
  for i in 1..49 loop g := g || public.pirots_pick(sp); end loop;

  if p_mode = 'ante' then
    for i in 1..ante_feathers loop g[1 + floor(random() * 49)::int] := 6; end loop;
  elsif p_mode = 'boost' then
    ups := '[{"color":1,"level":2},{"color":2,"level":2},{"color":3,"level":2},{"color":4,"level":2}]'::jsonb;
    res := public.pirots_apply(g, ups);
    intro := jsonb_build_object('grid', to_jsonb(g), 'powers', res->'powers');
    g := array(select x::int from jsonb_array_elements_text(res->'grid') with ordinality as t(x, ord) order by ord);
  end if;

  for t in 1..40 loop
    seen := array_fill(false, array[49]);
    rem := array_fill(false, array[49]);
    clusters := '[]'::jsonb;
    collected := '[]'::jsonb;
    ups := '[]'::jsonb;
    powers := '[]'::jsonb;
    spay := 0;
    won := false;

    -- Cluster suchen
    for s in 1..49 loop
      if not seen[s] then
        seen[s] := true;
        if g[s] between 1 and 4 then
          cells := array[s];
          k := 1;
          while k <= array_length(cells, 1) loop
            c := cells[k];
            k := k + 1;
            r := (c - 1) / 7;
            cc := (c - 1) % 7;
            nb := array[]::int[];
            if r > 0 then nb := nb || (c - 7); end if;
            if r < 6 then nb := nb || (c + 7); end if;
            if cc > 0 then nb := nb || (c - 1); end if;
            if cc < 6 then nb := nb || (c + 1); end if;
            foreach n in array nb loop
              if not seen[n] and g[n] = g[s] then
                seen[n] := true;
                cells := cells || n;
              end if;
            end loop;
          end loop;
          if array_length(cells, 1) >= 5 then
            won := true;
            color := g[s];
            cpay := base[color] * (array_length(cells, 1) - 4) * lvm[lvl[color]];
            spay := spay + cpay;
            prog[color] := prog[color] + array_length(cells, 1);
            foreach c in array cells loop rem[c] := true; end loop;
            clusters := clusters || jsonb_build_object('color', color, 'cells', to_jsonb(cells), 'pay', floor(cpay * p_bet)::bigint);
          end if;
        end if;
      end if;
    end loop;

    if not won then
      steps := steps || jsonb_build_object('grid', to_jsonb(g), 'clusters', clusters, 'collected', collected,
        'prog', to_jsonb(prog), 'lvl', to_jsonb(lvl), 'powers', powers, 'pay', 0);
      exit;
    end if;

    -- Spezialsymbole neben Gewinn-Clustern einsammeln
    for j in 0..jsonb_array_length(clusters) - 1 loop
      cl := clusters -> j;
      color := (cl->>'color')::int;
      for c in select jsonb_array_elements_text(cl->'cells')::int loop
        r := (c - 1) / 7;
        cc := (c - 1) % 7;
        nb := array[]::int[];
        if r > 0 then nb := nb || (c - 7); end if;
        if r < 6 then nb := nb || (c + 7); end if;
        if cc > 0 then nb := nb || (c - 1); end if;
        if cc < 6 then nb := nb || (c + 1); end if;
        foreach n in array nb loop
          if g[n] >= 5 and not rem[n] then
            rem[n] := true;
            if g[n] = 5 then
              blast := array[]::int[];
              for dr in -1..1 loop
                for dc in -1..1 loop
                  rr := (n - 1) / 7 + dr;
                  c2 := (n - 1) % 7 + dc;
                  if rr between 0 and 6 and c2 between 0 and 6 then
                    b := rr * 7 + c2 + 1;
                    if not rem[b] then
                      rem[b] := true;
                      blast := blast || b;
                      if g[b] between 1 and 4 then prog[g[b]] := prog[g[b]] + 1; end if;
                    end if;
                  end if;
                end loop;
              end loop;
              collected := collected || jsonb_build_object('cell', n, 'type', 5, 'by', color, 'blast', to_jsonb(blast));
            elsif g[n] = 6 then
              prog[color] := prog[color] + 4;
              collected := collected || jsonb_build_object('cell', n, 'type', 6, 'by', color);
            else
              cval := public.pirots_coin();
              cpay := cval * lvm[lvl[color]];
              spay := spay + cpay;
              collected := collected || jsonb_build_object('cell', n, 'type', 7, 'by', color, 'value', cval, 'pay', floor(cpay * p_bet)::bigint);
            end if;
          end if;
        end loop;
      end loop;
    end loop;

    -- Level-Ups
    for color in 1..4 loop
      while lvl[color] < 4 and prog[color] >= thr[lvl[color]] loop
        lvl[color] := lvl[color] + 1;
        ups := ups || jsonb_build_object('color', color, 'level', lvl[color]);
        if lvl[color] = 4 then spay := spay + f4; end if;
      end loop;
    end loop;

    total := total + spay;

    -- Schwerkraft und Nachfuellen
    ng := g;
    for cc in 0..6 loop
      w := 6;
      for r in reverse 6..0 loop
        if not rem[r * 7 + cc + 1] then
          ng[w * 7 + cc + 1] := g[r * 7 + cc + 1];
          w := w - 1;
        end if;
      end loop;
      for r in reverse w..0 loop
        ng[r * 7 + cc + 1] := public.pirots_pick(sp);
      end loop;
    end loop;

    steps := steps || jsonb_build_object('grid', to_jsonb(g), 'clusters', clusters, 'collected', collected,
      'prog', to_jsonb(prog), 'lvl', to_jsonb(lvl), 'levelups', ups, 'refill', to_jsonb(ng),
      'pay', floor(spay * p_bet)::bigint);

    -- Vogel-Kraefte auf das neue Feld anwenden
    res := public.pirots_apply(ng, ups);
    ng := array(select x::int from jsonb_array_elements_text(res->'grid') with ordinality as t(x, ord) order by ord);
    steps := jsonb_set(steps, array[(jsonb_array_length(steps) - 1)::text, 'powers'], res->'powers');
    g := ng;
  end loop;

  win := floor(least(total, 5000) * p_bet)::bigint;
  update public.profiles set money = money - cost + win where id = uid returning money into bal;

  return json_build_object('steps', steps, 'intro', intro, 'win', win, 'cost', cost, 'balance', bal);
end;
$$;

revoke all on function public.spin_pirots(bigint, text) from public, anon;
grant execute on function public.spin_pirots(bigint, text) to authenticated;
