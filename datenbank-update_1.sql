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

-- ===================== RENTIER-RAUSCH (Weihnachts-Slot) =====================
-- Typen: 1..4 Geschenk (Rot, Blau, Gruen, Gelb), 5..8 Rentier (Rot..Gelb), 9 Schlitten,
-- 10 Wegweiser, 11 Weihnachtsbaum, 12 Glocke, 13 Multiplikator-Geschenk, 14 goldenes MAX-WIN-Geschenk
create or replace function public.xmas_pick(sp numeric)
returns int
language plpgsql
as $$
declare
  r numeric := random();
  pd numeric := 0.017;
  ps numeric := 0.00044 * sp;
  pr numeric := 0.0035;
  pt numeric := 0.004;
  pb numeric := 0.004;
  acc numeric := 0;
begin
  acc := pd;      if r < acc then return 5; end if;
  acc := acc + pd; if r < acc then return 6; end if;
  acc := acc + pd; if r < acc then return 7; end if;
  acc := acc + pd; if r < acc then return 8; end if;
  acc := acc + ps; if r < acc then return 9; end if;
  acc := acc + pr; if r < acc then return 10; end if;
  acc := acc + pt; if r < acc then return 11; end if;
  acc := acc + pb; if r < acc then return 12; end if;
  return 1 + floor(random() * 4)::int;
end;
$$;

-- Wert eines Multiplikator-Geschenks: 5,10,25,50,100,1000, -1 = goldenes MAX WIN
create or replace function public.xmas_val()
returns int
language plpgsql
as $$
declare r numeric := random();
begin
  if r < 0.0005 then return -1; end if;
  if r < 0.0030 then return 1000; end if;
  if r < 0.0200 then return 100; end if;
  if r < 0.0700 then return 50; end if;
  if r < 0.1900 then return 25; end if;
  if r < 0.4500 then return 10; end if;
  return 5;
end;
$$;

create or replace function public.spin_xmas(p_bet bigint, p_mode text default 'normal')
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  cost bigint;
  base numeric[] := array[0.039, 0.043, 0.049, 0.058];
  price_buy int := 47;
  sp numeric := 1;
  ty int[] := array_fill(0, array[49]);
  v int[] := array_fill(0, array[49]);
  m int[] := array_fill(1, array[49]);
  cm int[] := array[1, 1, 1, 1];
  coll int[];
  steps jsonb := '[]'::jsonb;
  grid0 jsonb;
  pre jsonb; mid jsonb;
  j_col jsonb; j_bells jsonb; j_trees jsonb; j_santa jsonb; j_route jsonb; j_aff jsonb;
  total numeric := 0;
  steppay numeric;
  p numeric;
  win bigint;
  i int; c int; n int; d int; q int; rr int; cc int; dr int; dc int; nr int; nc int; k int; x int; val int; wr int; idx int; widx int;
  sc int; rc int; ncoll int; nstep int := 0;
  cand int[];
  from_c int[]; to_c int[]; dtypes int[];
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if p_bet not in (10, 50, 100, 500) then raise exception 'Ungueltiger Einsatz'; end if;
  if p_mode = 'normal' then cost := p_bet;
  elsif p_mode = 'ante' then cost := p_bet * 6 / 5; sp := 1.4;
  elsif p_mode = 'buy' then cost := p_bet * price_buy;
  else raise exception 'Unbekannter Modus'; end if;

  select money into bal from public.profiles where id = uid for update;
  if bal is null or bal < cost then raise exception 'Nicht genug Guthaben'; end if;

  for i in 1..49 loop ty[i] := public.xmas_pick(sp); end loop;

  if p_mode = 'buy' then
    -- alle 4 Rentiere auf dem Feld, dazu ein Schlitten direkt neben dem ersten
    for k in 1..4 loop
      cand := array(select g from generate_series(1, 49) g where ty[g] not between 5 and 8);
      x := cand[1 + floor(random() * array_length(cand, 1))::int];
      ty[x] := 4 + k; v[x] := 0; m[x] := 1;
      if k = 1 then d := x; end if;
    end loop;
    cand := array[]::int[];
    for q in 1..49 loop
      if ty[q] between 5 and 8 then
        rr := (q - 1) / 7; cc := (q - 1) % 7;
        for dr in -1..1 loop for dc in -1..1 loop
          nr := rr + dr; nc := cc + dc;
          if (dr <> 0 or dc <> 0) and nr between 0 and 6 and nc between 0 and 6 then
            if ty[nr * 7 + nc + 1] not between 5 and 8 then cand := cand || (nr * 7 + nc + 1); end if;
          end if;
        end loop; end loop;
      end if;
    end loop;
    if coalesce(array_length(cand, 1), 0) = 0 then cand := array(select g from generate_series(1, 49) g where ty[g] not between 5 and 8); end if;
    x := cand[1 + floor(random() * array_length(cand, 1))::int];
    ty[x] := 9;
  end if;

  grid0 := jsonb_build_object('ty', to_jsonb(ty), 'v', to_jsonb(v), 'm', to_jsonb(m));

  loop
    exit when nstep >= 25;
    -- Wer sammelt was ein?
    coll := array_fill(0, array[49]);
    ncoll := 0; sc := 0; rc := 0;
    for d in 1..49 loop
      if ty[d] between 5 and 8 then
        k := ty[d] - 4;
        rr := (d - 1) / 7; cc := (d - 1) % 7;
        for dr in -1..1 loop for dc in -1..1 loop
          nr := rr + dr; nc := cc + dc;
          if (dr <> 0 or dc <> 0) and nr between 0 and 6 and nc between 0 and 6 then
            n := nr * 7 + nc + 1;
            if coll[n] = 0 and (ty[n] = k or ty[n] between 9 and 14) then coll[n] := d; end if;
          end if;
        end loop; end loop;
      end if;
    end loop;
    for n in 1..49 loop
      if coll[n] > 0 then
        ncoll := ncoll + 1;
        if ty[n] = 9 then sc := sc + 1; end if;
        if ty[n] = 10 then rc := rc + 1; end if;
      end if;
    end loop;
    exit when ncoll = 0;
    nstep := nstep + 1;
    pre := jsonb_build_object('ty', to_jsonb(ty), 'v', to_jsonb(v), 'm', to_jsonb(m));
    j_col := '[]'::jsonb; j_bells := '[]'::jsonb; j_trees := '[]'::jsonb; j_santa := '[]'::jsonb; j_route := null;
    steppay := 0;

    -- Glocken: Farbe des einsammelnden Rentiers wird mehr wert
    for n in 1..49 loop
      if coll[n] > 0 and ty[n] = 12 then
        k := ty[coll[n]] - 4;
        cm[k] := least(cm[k] + 1, 10);
        j_bells := j_bells || jsonb_build_object('cell', n, 'by', coll[n], 'color', k, 'cm', cm[k]);
      end if;
    end loop;
    -- Baeume: Geschenke rundherum x2
    for n in 1..49 loop
      if coll[n] > 0 and ty[n] = 11 then
        j_aff := '[]'::jsonb;
        rr := (n - 1) / 7; cc := (n - 1) % 7;
        for dr in -1..1 loop for dc in -1..1 loop
          nr := rr + dr; nc := cc + dc;
          if (dr <> 0 or dc <> 0) and nr between 0 and 6 and nc between 0 and 6 then
            q := nr * 7 + nc + 1;
            if ty[q] in (1, 2, 3, 4, 13, 14) then
              m[q] := least(m[q] * 2, 8);
              j_aff := j_aff || to_jsonb(q);
            end if;
          end if;
        end loop; end loop;
        j_trees := j_trees || jsonb_build_object('cell', n, 'cells', j_aff);
      end if;
    end loop;
    -- Auszahlung
    for n in 1..49 loop
      if coll[n] > 0 then
        p := 0;
        if ty[n] between 1 and 4 then p := base[ty[n]] * cm[ty[n]] * m[n];
        elsif ty[n] = 13 then p := v[n] * m[n];
        elsif ty[n] = 14 then p := 5000;
        end if;
        steppay := steppay + p;
        j_col := j_col || jsonb_build_object('cell', n, 'ty', ty[n], 'by', coll[n], 'pay', round(p, 3), 'v', v[n], 'm', m[n]);
      end if;
    end loop;
    total := total + steppay;

    -- einsammeln, fallen lassen, auffuellen
    for n in 1..49 loop
      if coll[n] > 0 then ty[n] := 0; v[n] := 0; m[n] := 1; end if;
    end loop;
    for cc in 0..6 loop
      wr := 6;
      for rr in reverse 6..0 loop
        idx := rr * 7 + cc + 1;
        if ty[idx] <> 0 then
          widx := wr * 7 + cc + 1;
          if widx <> idx then
            ty[widx] := ty[idx]; v[widx] := v[idx]; m[widx] := m[idx];
            ty[idx] := 0; v[idx] := 0; m[idx] := 1;
          end if;
          wr := wr - 1;
        end if;
      end loop;
      for rr in reverse wr..0 loop
        idx := rr * 7 + cc + 1;
        ty[idx] := public.xmas_pick(sp); v[idx] := 0; m[idx] := 1;
      end loop;
    end loop;
    mid := jsonb_build_object('ty', to_jsonb(ty), 'v', to_jsonb(v), 'm', to_jsonb(m));

    -- Weihnachtsmann wirft Geschenke ab
    for i in 1..(sc * 3) loop
      cand := array(select g from generate_series(1, 49) g where ty[g] in (1, 2, 3, 4, 9, 10, 11, 12));
      exit when coalesce(array_length(cand, 1), 0) = 0;
      x := cand[1 + floor(random() * array_length(cand, 1))::int];
      val := public.xmas_val();
      if val = -1 then ty[x] := 14; v[x] := 0; else ty[x] := 13; v[x] := val; end if;
      m[x] := 1;
      j_santa := j_santa || jsonb_build_object('cell', x, 'ty', ty[x], 'v', v[x]);
    end loop;

    -- Wegweiser: Rentiere rennen weg und kommen woanders neu runter
    if rc > 0 then
      from_c := array(select g from generate_series(1, 49) g where ty[g] between 5 and 8);
      if coalesce(array_length(from_c, 1), 0) > 0 then
        dtypes := array[]::int[]; to_c := array[]::int[];
        foreach x in array from_c loop
          dtypes := dtypes || ty[x];
          ty[x] := 1 + floor(random() * 4)::int; v[x] := 0; m[x] := 1;
        end loop;
        foreach k in array dtypes loop
          cand := array(select g from generate_series(1, 49) g where ty[g] in (1, 2, 3, 4, 9, 10, 11, 12));
          exit when coalesce(array_length(cand, 1), 0) = 0;
          x := cand[1 + floor(random() * array_length(cand, 1))::int];
          ty[x] := k; v[x] := 0; m[x] := 1;
          to_c := to_c || x;
        end loop;
        j_route := jsonb_build_object('from', to_jsonb(from_c), 'to', to_jsonb(to_c), 'types', to_jsonb(dtypes));
      end if;
    end if;

    steps := steps || jsonb_build_object(
      'pre', pre, 'col', j_col, 'bells', j_bells, 'trees', j_trees, 'mid', mid,
      'santa', j_santa, 'route', j_route,
      'post', jsonb_build_object('ty', to_jsonb(ty), 'v', to_jsonb(v), 'm', to_jsonb(m)),
      'cm', to_jsonb(cm), 'pay', round(steppay, 3)
    );
  end loop;

  win := round(least(total, 5000) * p_bet)::bigint;
  update public.profiles set money = money - cost + win where id = uid returning money into bal;

  return json_build_object('grid0', grid0, 'steps', steps, 'win', win, 'cost', cost, 'balance', bal);
end;
$$;
revoke all on function public.spin_xmas(bigint, text) from public, anon;
grant execute on function public.spin_xmas(bigint, text) to authenticated;

-- Notfall-Guthaben: Wer unter 10 Guthaben hat, kann "Marius ist der geilste" schreiben
-- und bekommt 10.000. Hoechstens einmal pro Stunde. Die Pruefung laeuft auf dem Server.
alter table public.profiles add column if not exists last_refill timestamptz;

create or replace function public.claim_refill(p_text text)
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  last_t timestamptz;
  norm text;
  wait_min int;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  norm := lower(regexp_replace(coalesce(p_text, ''), '[^[:alpha:] ]', '', 'g'));
  norm := trim(regexp_replace(norm, '\s+', ' ', 'g'));
  if norm not in ('marius ist der geilste', 'marius der geilste') then
    raise exception 'Das ist nicht der richtige Satz';
  end if;

  select money, last_refill into bal, last_t from public.profiles where id = uid for update;
  if bal is null then raise exception 'Kein Profil gefunden'; end if;
  if bal >= 10 then raise exception 'Das geht nur, wenn dein Guthaben unter 10 liegt'; end if;
  if last_t is not null and now() - last_t < interval '1 hour' then
    wait_min := ceil(extract(epoch from (last_t + interval '1 hour' - now())) / 60)::int;
    raise exception 'Noch % Minute(n) warten', wait_min;
  end if;

  update public.profiles set money = money + 10000, last_refill = now() where id = uid returning money into bal;
  return json_build_object('balance', bal);
end;
$$;
revoke all on function public.claim_refill(text) from public, anon;
grant execute on function public.claim_refill(text) to authenticated;


-- ===================== WESTERN-DUELL (Sheriff gegen Outlaw) =====================
-- Symbole: 1..4 Kartenfarben, 5 Hufeisen, 6 Stiefel, 7 Whiskey, 8 Revolver, 9 Goldsack,
--          10 Sheriff (Wild), 11 Outlaw (Wild), 12 Scatter (Steckbrief)
drop function if exists public.duel_round(numeric, numeric, numeric, numeric, int, int[], text[]);
drop function if exists public.spin_duel(bigint, text);

create or replace function public.duel_dm(lo int)
returns int
language plpgsql
as $$
declare r numeric := random(); m int;
begin
  m := case when r < 0.26 then 2 when r < 0.48 then 3 when r < 0.64 then 4 when r < 0.76 then 5
            when r < 0.86 then 8 when r < 0.93 then 10 when r < 0.968 then 15 when r < 0.988 then 25
            when r < 0.998 then 50 else 100 end;
  return greatest(m, lo);
end;
$$;

create or replace function public.duel_pick(psc numeric)
returns int
language plpgsql
as $$
declare
  w numeric[] := array[16, 15, 14, 13, 12, 10, 8, 6, 5];
  x numeric; i int;
begin
  if random() < psc then return 12; end if;
  x := random() * 99;
  for i in 1..9 loop
    x := x - w[i];
    if x < 0 then return i; end if;
  end loop;
  return 9;
end;
$$;

create or replace function public.duel_round(pw numeric, pd numeric, psc numeric, kf numeric, dfloor int, stk int[], stkt text[])
returns jsonb
language plpgsql
as $$
declare
  pt numeric[] := array[
    [0.05, 0.12, 0.30], [0.05, 0.12, 0.30], [0.06, 0.15, 0.38], [0.06, 0.15, 0.38], [0.08, 0.20, 0.50],
    [0.10, 0.30, 0.80], [0.16, 0.50, 1.40], [0.24, 0.80, 2.40], [0.40, 1.40, 4.00]];
  g int[] := array_fill(0, array[20]);
  wild boolean[] := array[false, false, false, false, false];
  wmult int[] := array[0, 0, 0, 0, 0];
  reels jsonb := '[]'::jsonb;
  wins jsonb := '[]'::jsonb;
  cells jsonb;
  c int; r int; s int; l int; cnt int; ways numeric; mm int := 0; scat int := 0;
  sr int; orow int; ms int; mo int; win_t text; t text; pay_s numeric; total numeric := 0;
begin
  for c in 0..4 loop
    if stk[c + 1] > 0 then
      wild[c + 1] := true; wmult[c + 1] := stk[c + 1];
      reels := reels || jsonb_build_object('c', c, 'kind', 'sticky', 'w', stkt[c + 1], 'mult', stk[c + 1]);
    elsif random() < pw then
      wild[c + 1] := true;
      if random() < pd then
        sr := floor(random() * 3)::int;
        orow := sr + 1 + floor(random() * (3 - sr))::int;
        ms := public.duel_dm(dfloor); mo := public.duel_dm(dfloor);
        if random() < 0.5 then win_t := 'S'; wmult[c + 1] := ms; else win_t := 'O'; wmult[c + 1] := mo; end if;
        g[c * 4 + sr + 1] := 10; g[c * 4 + orow + 1] := 11;
        reels := reels || jsonb_build_object('c', c, 'kind', 'duel', 's_row', sr, 'o_row', orow,
                                             's_m', ms, 'o_m', mo, 'w', win_t, 'mult', wmult[c + 1]);
      else
        t := case when random() < 0.5 then 'S' else 'O' end;
        sr := floor(random() * 4)::int;
        g[c * 4 + sr + 1] := case when t = 'S' then 10 else 11 end;
        wmult[c + 1] := 0;
        reels := reels || jsonb_build_object('c', c, 'kind', 'solo', 'w', t, 'row', sr, 'mult', 1);
      end if;
    end if;
  end loop;
  for c in 0..4 loop
    for r in 0..3 loop
      if g[c * 4 + r + 1] = 0 and not wild[c + 1] then
        g[c * 4 + r + 1] := public.duel_pick(psc);
        if g[c * 4 + r + 1] = 12 then scat := scat + 1; end if;
      elsif g[c * 4 + r + 1] = 0 then
        g[c * 4 + r + 1] := public.duel_pick(0);
      end if;
    end loop;
    mm := mm + wmult[c + 1];
  end loop;

  for s in 1..9 loop
    ways := 1; l := 0; cells := '[]'::jsonb;
    for c in 0..4 loop
      cnt := 0;
      if wild[c + 1] then cnt := 4;
      else for r in 0..3 loop if g[c * 4 + r + 1] = s then cnt := cnt + 1; end if; end loop; end if;
      exit when cnt = 0;
      ways := ways * cnt; l := l + 1;
      for r in 0..3 loop
        if wild[c + 1] or g[c * 4 + r + 1] = s then cells := cells || to_jsonb(c * 4 + r + 1); end if;
      end loop;
    end loop;
    if l >= 3 then
      pay_s := pt[s][l - 2] * ways * greatest(mm, 1) * kf;
      total := total + pay_s;
      wins := wins || jsonb_build_object('sym', s, 'len', l, 'ways', ways, 'mult', greatest(mm, 1), 'pay', round(pay_s, 4), 'cells', cells);
    end if;
  end loop;
  return jsonb_build_object('grid', to_jsonb(g), 'reels', reels, 'wins', wins, 'pay', total, 'scat', scat, 'mult', greatest(mm, 1));
end;
$$;

create or replace function public.spin_duel(p_bet bigint, p_mode text default 'normal')
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  cost bigint;
  pw numeric := 0.035;
  pd numeric := 0.22;
  psc numeric := 0.0235;
  kbase numeric := 0.48;
  kbon numeric[] := array[1.2, 1.5];
  price numeric[] := array[37, 74];
  scat_pay numeric[] := array[0, 0, 0, 1, 3, 10];
  bonus int := 0;
  nspins int;
  res jsonb;
  rounds jsonb := '[]'::jsonb;
  total numeric := 0;
  rpay numeric; spay numeric;
  win bigint;
  i int; sc int; rr jsonb;
  stk int[] := array[0, 0, 0, 0, 0];
  stkt text[] := array['', '', '', '', ''];
  pw2 numeric; pd2 numeric; dfl int;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if p_bet not in (10, 50, 100, 500) then raise exception 'Ungueltiger Einsatz'; end if;
  if p_mode = 'normal' then cost := p_bet;
  elsif p_mode = 'ante' then cost := p_bet * 5 / 4; psc := psc * 1.2;
  elsif p_mode = 'buy3' then cost := round(p_bet * price[1]); bonus := 1;
  elsif p_mode = 'buy4' then cost := round(p_bet * price[2]); bonus := 2;
  else raise exception 'Unbekannter Modus'; end if;

  select money into bal from public.profiles where id = uid for update;
  if bal is null or bal < cost then raise exception 'Nicht genug Guthaben'; end if;

  if bonus = 0 then
    res := public.duel_round(pw, pd, psc, kbase, 2, stk, stkt);
    sc := (res->>'scat')::int;
    spay := scat_pay[least(sc, 5) + 1];
    rpay := (res->>'pay')::numeric + spay;
    total := rpay;
    rounds := rounds || (res || jsonb_build_object('free', false, 'scat_pay', spay, 'pay', round(rpay, 4)));
    if sc >= 3 then bonus := case when sc = 3 then 1 else 2 end; if sc >= 5 then bonus := 3; end if; end if;
  end if;

  if bonus > 0 then
    nspins := case bonus when 1 then 10 when 2 then 8 else 10 end;
    pw2 := case bonus when 1 then pw * 1.5 else pw end;
    pd2 := case bonus when 1 then pd * 1.4 else pd end;
    dfl := case bonus when 1 then 3 else 2 end;
    for i in 1..nspins loop
      res := public.duel_round(pw2, pd2, 0, kbon[least(bonus, 2)], dfl, stk, stkt);
      rpay := (res->>'pay')::numeric;
      total := total + rpay;
      if bonus >= 2 then
        for rr in select * from jsonb_array_elements(res->'reels') loop
          if rr->>'kind' = 'duel' then
            stk[(rr->>'c')::int + 1] := (rr->>'mult')::int;
            stkt[(rr->>'c')::int + 1] := rr->>'w';
          end if;
        end loop;
      end if;
      rounds := rounds || (res || jsonb_build_object('free', true, 'bonus', least(bonus, 2), 'spin', i, 'spins', nspins, 'pay', round(rpay, 4)));
    end loop;
  end if;

  win := round(least(total, 5000) * p_bet)::bigint;
  update public.profiles set money = money - cost + win where id = uid returning money into bal;
  return json_build_object('rounds', rounds, 'win', win, 'cost', cost, 'balance', bal);
end;
$$;
revoke all on function public.spin_duel(bigint, text) from public, anon;
grant execute on function public.spin_duel(bigint, text) to authenticated;


-- ===================== KRAKEN GOLD (Tiefsee, 6 Walzen, 2-7 Zeilen, Tumble) =====================
-- Symbole: 1 Koralle, 2 Seestern, 3 Muschel, 4 Qualle, 5 Anker, 6 Kompass, 7 Dreizack, 8 Schatztruhe,
--          9 Krakenauge (Wild, nur Walzen 2-5, bleibt beim Tumble), 10 Perle (Scatter)
drop function if exists public.abyss_round(numeric, numeric, numeric, boolean, int);
drop function if exists public.spin_abyss(bigint, text);

create or replace function public.abyss_pick(c int, pw numeric, psc numeric)
returns int
language plpgsql
as $$
declare
  w numeric[] := array[18, 17, 16, 15, 11, 9, 8, 6];
  x numeric; i int;
begin
  if c between 1 and 4 and random() < pw then return 9; end if;
  if random() < psc then return 10; end if;
  x := random() * 100;
  for i in 1..8 loop
    x := x - w[i];
    if x < 0 then return i; end if;
  end loop;
  return 8;
end;
$$;

-- Gewinnwege auswerten: g = 6 Walzen x 7 Plaetze (Index c*7 + r + 1, r=0 oben), h = Hoehe je Walze
create or replace function public.abyss_eval(g int[], h int[])
returns jsonb
language plpgsql
as $$
declare
  pt numeric[] := array[
    [0.04, 0.08, 0.16, 0.40], [0.04, 0.08, 0.16, 0.40], [0.05, 0.10, 0.20, 0.50], [0.05, 0.10, 0.20, 0.50],
    [0.08, 0.16, 0.40, 1.00], [0.10, 0.25, 0.60, 1.60], [0.16, 0.40, 1.00, 2.50], [0.30, 0.80, 2.00, 5.00]];
  s int; c int; r int; cnt int; l int; ways numeric; cells jsonb; wins jsonb := '[]'::jsonb; total numeric := 0; p numeric;
begin
  for s in 1..8 loop
    ways := 1; l := 0; cells := '[]'::jsonb;
    for c in 0..5 loop
      cnt := 0;
      for r in 0..h[c + 1] - 1 loop
        if g[c * 7 + r + 1] = s or g[c * 7 + r + 1] = 9 then cnt := cnt + 1; end if;
      end loop;
      exit when cnt = 0;
      ways := ways * cnt; l := l + 1;
      for r in 0..h[c + 1] - 1 loop
        if g[c * 7 + r + 1] = s or g[c * 7 + r + 1] = 9 then cells := cells || to_jsonb(c * 7 + r + 1); end if;
      end loop;
    end loop;
    if l >= 3 then
      p := pt[s][l - 2] * ways;
      total := total + p;
      wins := wins || jsonb_build_object('sym', s, 'len', l, 'ways', ways, 'pay', round(p, 4), 'cells', cells);
    end if;
  end loop;
  return jsonb_build_object('wins', wins, 'total', total);
end;
$$;

create or replace function public.abyss_round(pw numeric, psc numeric, kf numeric, fs boolean, mult_in int)
returns jsonb
language plpgsql
as $$
declare
  h int[] := array[0, 0, 0, 0, 0, 0];
  g int[] := array_fill(0, array[42]);
  steps jsonb := '[]'::jsonb;
  ev jsonb; wj jsonb; cellj jsonb;
  c int; r int; i int; n int;
  scat int := 0;
  tn int := 0;
  curm int := mult_in;
  m int;
  total numeric := 0; sp numeric;
  ladder int[] := array[1, 2, 3, 5];
  rem boolean[];
  col int[]; surv int[]; fresh int;
  cap int := 50;
begin
  for c in 0..5 loop
    h[c + 1] := 2 + floor(random() * 6)::int;
    for r in 0..h[c + 1] - 1 loop
      g[c * 7 + r + 1] := public.abyss_pick(c, pw, psc);
      if g[c * 7 + r + 1] = 10 then scat := scat + 1; end if;
    end loop;
  end loop;

  for i in 1..40 loop
    ev := public.abyss_eval(g, h);
    if (ev->>'total')::numeric = 0 then
      steps := steps || jsonb_build_object('grid', to_jsonb(g), 'wins', '[]'::jsonb, 'mult', 0, 'pay', 0);
      exit;
    end if;
    m := case when fs then curm else ladder[least(tn + 1, 4)] end;
    sp := (ev->>'total')::numeric * m * kf;
    total := total + sp;
    steps := steps || jsonb_build_object('grid', to_jsonb(g), 'wins', ev->'wins', 'mult', m, 'pay', round(sp, 4));
    -- gewinnende Symbole (ausser Wild) entfernen, Rest faellt nach unten, oben kommen neue Symbole
    rem := array_fill(false, array[42]);
    for wj in select * from jsonb_array_elements(ev->'wins') loop
      for cellj in select * from jsonb_array_elements(wj->'cells') loop
        n := (cellj #>> '{}')::int;
        if g[n] <> 9 then rem[n] := true; end if;
      end loop;
    end loop;
    for c in 0..5 loop
      surv := array[]::int[]; fresh := 0;
      for r in 0..h[c + 1] - 1 loop
        if rem[c * 7 + r + 1] then fresh := fresh + 1; else surv := surv || g[c * 7 + r + 1]; end if;
      end loop;
      col := array[]::int[];
      for r in 1..fresh loop col := col || public.abyss_pick(c, pw, 0); end loop;
      col := col || surv;
      for r in 0..h[c + 1] - 1 loop g[c * 7 + r + 1] := col[r + 1]; end loop;
    end loop;
    if fs then curm := least(curm + 1, cap); else tn := tn + 1; end if;
  end loop;
  return jsonb_build_object('heights', to_jsonb(h), 'steps', steps, 'scat', scat, 'pay', total, 'mult_end', curm);
end;
$$;

create or replace function public.spin_abyss(p_bet bigint, p_mode text default 'normal')
returns json
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  bal bigint;
  cost bigint;
  pw numeric := 0.0015;
  psc numeric := 0.0215;
  kbase numeric := 0.125;
  kfs numeric := 0.40;
  price numeric := 125;
  scat_pay numeric[] := array[0, 0, 0, 0, 3, 10, 40];
  res jsonb;
  rounds jsonb := '[]'::jsonb;
  total numeric := 0;
  sc int; fs_left int := 0; fs_done int := 0; curm int := 1; spay numeric;
  started boolean := false;
begin
  if uid is null then raise exception 'Nicht angemeldet'; end if;
  if p_bet not in (10, 50, 100, 500) then raise exception 'Ungueltiger Einsatz'; end if;
  if p_mode = 'normal' then cost := p_bet;
  elsif p_mode = 'ante' then cost := p_bet * 5 / 4; psc := psc * 1.07;
  elsif p_mode = 'buy' then cost := round(p_bet * price); fs_left := 10; started := true;
  else raise exception 'Unbekannter Modus'; end if;

  select money into bal from public.profiles where id = uid for update;
  if bal is null or bal < cost then raise exception 'Nicht genug Guthaben'; end if;

  if not started then
    res := public.abyss_round(pw, psc, kbase, false, 1);
    sc := (res->>'scat')::int;
    spay := scat_pay[least(sc, 6) + 1];
    total := (res->>'pay')::numeric + spay;
    rounds := rounds || (res || jsonb_build_object('free', false, 'scat_pay', spay, 'pay', round((res->>'pay')::numeric + spay, 4)));
    if sc >= 4 then fs_left := 10 + (least(sc, 6) - 4) * 4; end if;
  end if;

  while fs_left > 0 loop
    fs_left := fs_left - 1; fs_done := fs_done + 1;
    res := public.abyss_round(pw, psc * 1.6, kfs, true, curm);
    sc := (res->>'scat')::int;
    spay := 0;
    if sc >= 3 and fs_done < 40 then fs_left := fs_left + 5; spay := 0; end if;
    curm := (res->>'mult_end')::int;
    total := total + (res->>'pay')::numeric;
    rounds := rounds || (res || jsonb_build_object('free', true, 'spin', fs_done, 'retrigger', (sc >= 3), 'pay', round((res->>'pay')::numeric, 4)));
  end loop;

  total := least(total, 5000);
  update public.profiles set money = money - cost + round(total * p_bet)::bigint where id = uid returning money into bal;
  return json_build_object('rounds', rounds, 'win', round(total * p_bet)::bigint, 'cost', cost, 'balance', bal);
end;
$$;
revoke all on function public.spin_abyss(bigint, text) from public, anon;
grant execute on function public.spin_abyss(bigint, text) to authenticated;


-- Supabase soll die neuen Funktionen sofort kennen
notify pgrst, 'reload schema';
