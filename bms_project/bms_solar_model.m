%% BMS + Solar PV + Degradation simulation (base MATLAB only, R2019b+)
% Batch 15 - Battery Management and Storage Support System
% Run this file. It simulates 8 scenarios over 24 h, prints a summary table,
% draws plots and writes dashboard/data/results.json for the website.
clear; clc; close all;

%% ---------------- PARAMETERS (replace placeholders with cited values) ----
p.dt   = 10;        % time step (s)
p.Ns   = 13;        % cells in series (13S Li-ion, ~48 V nominal)
p.Cn   = 100;       % rated capacity (Ah)
p.R0   = 0.02;      % pack internal resistance (ohm)
p.Vmax = 54.6;      % over-voltage limit (V)
p.Vmin = 40;        % under-voltage limit (V)
p.Imax = 80;        % over-current limit (A)
p.Tmax = 45;        % over-temperature limit (C)
p.Rth  = 0.3;       % thermal resistance (K/W)
p.Cth  = 20000;     % thermal capacity (J/K)
p.Ppv  = 3000;      % PV rated power (W)
p.EF   = 0.71;      % grid emission factor kgCO2/kWh  <-- USE LATEST CEA VALUE
p.EFCeol = 1500;    % equivalent full cycles to 80% SoH <-- USE DATASHEET VALUE

%% ---------------- SCENARIOS ---------------------------------------------
%                 name              label                          cloudy loadScale bms soc0 Tamb
S = [ mk('clear',        'Clear day (BMS ON)',            0, 1.0, 1, 0.50, 30)
      mk('cloudy',       'Cloudy day (BMS ON)',           1, 1.0, 1, 0.50, 30)
      mk('over_off',     'Overcharge, BMS OFF',           0, 0.5, 0, 0.90, 30)
      mk('over_on',      'Overcharge, BMS ON',            0, 0.5, 1, 0.90, 30)
      mk('deep_off',     'Deep discharge, BMS OFF',       1, 2.5, 0, 0.30, 30)
      mk('deep_on',      'Deep discharge, BMS ON',        1, 2.5, 1, 0.30, 30)
      mk('highcurrent',  'High current load, BMS ON',     0, 4.0, 1, 0.80, 30)
      mk('hightemp',     'High ambient temp, BMS ON',     0, 1.5, 1, 0.50, 42) ];

%% ---------------- RUN ----------------------------------------------------
R = cell(numel(S),1);
for k = 1:numel(S)
    R{k} = run_day(p, S(k));
end

%% ---------------- SUMMARY TABLE -----------------------------------------
M = cellfun(@(r) r.m, R);
T = struct2table(M);
T.Properties.RowNames = {S.name};
disp(T);

%% ---------------- PLOTS --------------------------------------------------
for k = 1:numel(S)
    r = R{k}; h = r.h;
    figure('Name',S(k).label,'Position',[100 100 1000 650]);
    tl = tiledlayout(3,2); title(tl,S(k).label);
    nexttile; plot(h,r.Ppv,h,r.Pl); ylabel('Power (W)'); legend('PV','Load'); grid on;
    nexttile; plot(h,r.V);   ylabel('Voltage (V)');  yline(p.Vmax,'r--'); yline(p.Vmin,'r--'); grid on;
    nexttile; plot(h,r.I);   ylabel('Current (A, + = discharge)'); grid on;
    nexttile; plot(h,100*r.soc); ylabel('SoC (%)'); yline(100,'r--'); yline(10,'r--'); grid on;
    nexttile; plot(h,r.T);   ylabel('Temperature (C)'); yline(p.Tmax,'r--'); grid on;
    nexttile; stairs(h,r.flt); ylabel('Fault code'); yticks(0:4);
    yticklabels({'OK','OverV','UnderV','OverI','OverT'}); xlabel('Hour'); grid on;
end

%% ---------------- EXPORT FOR WEBSITE ------------------------------------
if ~exist('dashboard/data','dir'), mkdir('dashboard/data'); end
out.params = p; out.scenarios = struct();
for k = 1:numel(S)
    r = R{k}; i = 1:round(300/p.dt):numel(r.h);   % one point per 5 min
    d.label = S(k).label;
    d.t = r.h(i)'; d.Ppv = r.Ppv(i)'; d.Pload = r.Pl(i)'; d.V = r.V(i)';
    d.I = r.I(i)'; d.SoC = 100*r.soc(i)'; d.T = r.T(i)'; d.fault = r.flt(i)';
    d.summary = r.m;
    out.scenarios.(S(k).name) = d;
end
fid = fopen('dashboard/data/results.json','w'); fprintf(fid,'%s',jsonencode(out)); fclose(fid);
js = ['window.RESULTS = ' jsonencode(out) ';'];
fid = fopen('dashboard/data/results.js','w'); fprintf(fid,'%s',js); fclose(fid);
disp('Wrote dashboard/data/results.json and results.js');

%% ---------------- LONG-TERM AGEING (10 years) ---------------------------
% fade = mult*(k_cycle*EFC + k_cal*sqrt(age_hours)); EFC/day and mean temperature
% come from the simulated days above (clear day at 30 C, high-ambient day at 42 C).
kc = 0.2/p.EFCeol;      % <-- ILLUSTRATIVE: replace with datasheet / test-data value
kcal = 2.1e-4;          % <-- ILLUSTRATIVE: replace with datasheet / test-data value
idx = [1 8]; names = {'normal_temperature','high_ambient_temperature'};
labs = {'Normal (30 C ambient)','High ambient (42 C)'};
days = (0:30:3650)'; cs = cell(1,2);
for c = 1:2
    r = R{idx(c)}; mult = exp(0.05*(r.Tmean-25));
    efc = r.efcDay*days;
    soh = 100*min(1,max(0, 1 - mult*(kc*efc + kcal*sqrt(days*24))));
    e80 = find(soh <= 80, 1);
    a.model_case = names{c}; a.label = labs{c}; a.rated_capacity_Ah = p.Cn;
    a.Tmean_C = r.Tmean; a.efc_per_day = r.efcDay;
    a.final_soh_percent = soh(end); a.capacity_fade_percent = 100 - soh(end);
    a.equivalent_full_cycles = efc(end); a.capacity_remaining_Ah = p.Cn*soh(end)/100;
    a.years_to_80 = []; if ~isempty(e80), a.years_to_80 = days(e80)/365; end
    a.ageing_model = 'illustrative_prototype (unvalidated)';
    a.series = struct('years',days'/365,'efc',efc','soh',soh','cap',p.Cn*soh'/100);
    cs{c} = a; clear a;
    writetable(table(days/365,efc,soh,p.Cn*soh/100,'VariableNames', ...
        {'years','efc','soh_percent','capacity_remaining_Ah'}), ...
        ['dashboard/data/degradation_timeseries_' names{c} '.csv']);
end
deg.cases = cs;
fid = fopen('dashboard/data/degradation.js','w'); fprintf(fid,'%s',['window.DEGRADATION = ' jsonencode(deg) ';']); fclose(fid);
fid = fopen('dashboard/data/degradation_summary.json','w'); fprintf(fid,'%s',jsonencode(deg)); fclose(fid);
disp('Wrote degradation.js, degradation_summary.json and CSV files');

%% ======================= LOCAL FUNCTIONS ================================
function s = mk(name,label,cloudy,loadScale,bms,soc0,Tamb)
    s = struct('name',name,'label',label,'cloudy',cloudy,'loadScale',loadScale, ...
               'bms',bms,'soc0',soc0,'Tamb',Tamb);
end

function r = run_day(p, sc)
    dt = p.dt; n = round(86400/dt); h = (0:n-1)'*dt/3600;
    % --- irradiance profile (sunrise 6 AM, sunset 6 PM)
    G = 1000*max(0, sin(pi*(h-6)/12)); G(h<6 | h>18) = 0;
    if sc.cloudy
        rng(1); cf = min(1, max(0.15, 0.5 + 3*(movmean(rand(n,1),60)-0.5)));
        G = G.*cf;
    end
    % --- load profile
    Pl = 300*ones(n,1); Pl(h>=6 & h<9) = 600; Pl(h>=18 & h<23) = 1200;
    Pl = Pl*sc.loadScale;

    [V,I,soc,Tb,flt,Ppv,Ps] = deal(zeros(n,1));
    s = sc.soc0; Tc = sc.Tamb; fade = 0; chgLock = false; disLock = false;

    for k = 1:n
        Tcell = sc.Tamb + 0.03*G(k);
        Ppv(k) = max(0, p.Ppv*G(k)/1000*(1 - 0.004*(Tcell-25)));
        Rb  = p.R0*(1 + 2*fade);                              % resistance grows with ageing
        sc_ = min(s,1);
        Voc = p.Ns*(3.0 + 1.1*sc_ + 0.1*sc_^3 + 2*max(s-1,0)); % simple OCV curve
        net = Ppv(k) - Pl(k); f = 0;

        if net >= 0                                            % surplus PV: charge
            Pc = net;
            if sc.bms && (chgLock || Tc >= p.Tmax)
                Pc = 0; f = 1 + 3*(Tc >= p.Tmax);              % 1 OverV, 4 OverT
            end
            i_ = -(-Voc + sqrt(Voc^2 + 4*Rb*Pc))/(2*Rb);
            served = Pl(k);
        else                                                   % deficit: discharge
            Pd = -net;
            if s <= 0 || (sc.bms && (disLock || Tc >= p.Tmax))
                Pd = 0; f = 2 + 2*(sc.bms && Tc >= p.Tmax);    % 2 UnderV, 4 OverT
            end
            Pd = min(Pd, 0.99*Voc^2/(4*Rb));
            i_ = (Voc - sqrt(Voc^2 - 4*Rb*Pd))/(2*Rb);
            if sc.bms && abs(i_) > p.Imax, i_ = 0; f = 3; end  % over-current trip
            served = Ppv(k) + i_*(Voc - i_*Rb);
        end
        Vt = Voc - i_*Rb;

        % --- coulomb counting with ageing-adjusted capacity
        Cnow = p.Cn*(1 - fade);
        ieff = i_; if i_ < 0, ieff = 0.99*i_; end
        s = s - ieff*dt/(Cnow*3600);  s = max(s, 0); s = min(s, 1.10);

        % --- thermal model
        Tc = Tc + dt*(i_^2*Rb - (Tc - sc.Tamb)/p.Rth)/p.Cth;

        % --- degradation (throughput x stress)
        stress = exp(0.05*(Tc-25)) * (1 + 4*(s>0.98 | s<0.10)) * (1 + (abs(i_)>p.Imax));
        fade = fade + (0.2/p.EFCeol) * abs(i_)*dt/3600/(2*p.Cn) * stress;

        % --- BMS latches with hysteresis
        if sc.bms
            if s >= 0.95 || Vt >= p.Vmax, chgLock = true; elseif s < 0.90, chgLock = false; end
            if s <= 0.10 || Vt <= p.Vmin, disLock = true; elseif s >= 0.15, disLock = false; end
        end
        V(k)=Vt; I(k)=i_; soc(k)=s; Tb(k)=Tc; flt(k)=f; Ps(k)=served;
    end

    % --- metrics
    k3 = dt/3.6e6;
    E_pv  = sum(Ppv)*k3;           E_load = sum(Ps)*k3;
    E_chg = sum(max(-I,0).*V)*k3;  E_dis  = sum(max(I,0).*V)*k3;
    E_dir = sum(min(Ppv,Pl))*k3;
    dEst  = (soc(end) - sc.soc0)*p.Cn*48/1000;
    m.PV_kWh        = E_pv;
    m.Load_kWh      = E_load;
    m.Unserved_kWh  = sum(Pl)*k3 - E_load;
    m.Charged_kWh   = E_chg;
    m.Discharged_kWh= E_dis;
    m.RoundTrip_pct = 100*(E_dis + dEst)/max(E_chg,1e-9);
    m.SolarUsed_pct = 100*(E_dir + E_chg)/max(E_pv,1e-9);
    m.CO2avoided_kg = (E_dir + E_dis)*p.EF;
    m.Overcharge_h  = sum(soc > 1.0)*dt/3600;
    m.DeepDisch_h   = sum(soc <= 0.10)*dt/3600;
    m.OverCurr_h    = sum(abs(I) > p.Imax)*dt/3600;
    m.MaxTemp_C     = max(Tb);
    m.FadePerDay_pct= 100*fade;
    m.YearsTo80SoH  = 0.2/max(fade,1e-12)/365;   % assumes the same day repeats
    r = struct('h',h,'Ppv',Ppv,'Pl',Pl,'V',V,'I',I,'soc',soc,'T',Tb,'flt',flt,'m',m, ...
                'efcDay',sum(abs(I))*dt/3600/(2*p.Cn),'Tmean',mean(Tb));
end
