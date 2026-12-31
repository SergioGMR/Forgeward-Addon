-- Physical departures. UiMap IDs and percentages, never area IDs or taxi arrival coordinates.
-- Sources and per-direction validation notes in docs/VIAJES-F3.md.
local _,ns=...
local T=ns.V5.T
local J={masters={},connections={},version=1}
ns.Journey=J
local A,H="Alliance","Horde"
local function point(m,x,y) return {mapId=m,x=x,y=y} end
local function master(id,side,npc,m,x,y,es,en)
  J.masters[id]={side=side,npc=npc,point=point(m,x,y),name=T(es,en)}
end
-- TaxiNodes, faction, creature, uiMap, spawn. Polestar 2026.12.1, not landing points.
master(2,A,352,1453,71.3,72.2,"Ventormenta","Stormwind")
master(4,A,523,1436,56.5,52.7,"Colina del Centinela","Sentinel Hill")
master(5,A,931,1433,25.5,59.4,"Villa del Lago","Lakeshire")
master(6,A,1573,1455,55.5,47.7,"Forjaz","Ironforge")
master(7,A,1571,1437,9.5,59.7,"Puerto de Menethil","Menethil Harbor")
master(8,A,1572,1432,33.9,51,"Thelsamar","Thelsamar")
master(10,H,2226,1421,45.6,42.6,"El Sepulcro","The Sepulcher")
master(11,H,4551,1458,63.2,48.6,"Entrañas","Undercity")
master(12,A,2409,1431,77.5,44.3,"Villa Oscura","Darkshire")
master(13,H,2389,1424,60.1,18.6,"Molino Tarren","Tarren Mill")
master(14,A,2432,1424,49.3,52.3,"Costasur","Southshore")
master(16,A,2835,1417,45.7,46.1,"Refugio de la Zaga","Refuge Pointe")
master(17,H,2851,1417,73,32.7,"Sentencia","Hammerfall")
master(18,H,2858,1434,26.9,77.1,"Bahía del Botín","Booty Bay")
master(19,A,2859,1434,27.5,77.8,"Bahía del Botín","Booty Bay")
master(20,H,1387,1434,32.5,29.4,"Grom’gol","Grom’gol")
master(21,H,2861,1418,4,44.8,"Kargath","Kargath")
master(22,H,2995,1456,47,49.8,"Cima del Trueno","Thunder Bluff")
master(23,H,3310,1454,45.1,63.9,"Orgrimmar","Orgrimmar")
master(25,H,3615,1413,51.5,30.3,"El Cruce","Crossroads")
master(26,A,3838,1438,58.4,94,"Rut’theran","Rut’theran")
master(27,A,3841,1439,36.3,45.6,"Auberdine","Auberdine")
master(28,A,4267,1440,34.4,48,"Astranaar","Astranaar")
master(29,H,4312,1442,45.1,59.8,"Refugio Roca del Sol","Sun Rock Retreat")
master(30,H,4317,1441,45.1,49.1,"Poblado Viento Libre","Freewind Post")
master(32,A,4321,1445,67.5,51.3,"Theramore","Theramore")
master(38,H,6726,1443,21.6,74.1,"Aldea Cazasombras","Shadowprey Village")
master(39,A,7823,1446,51,29.3,"Gadgetzan","Gadgetzan")
master(40,H,7824,1446,51.6,25.4,"Gadgetzan","Gadgetzan")
master(42,H,8020,1444,75.4,44.4,"Campamento Mojache","Camp Mojache")
master(55,H,11899,1445,35.6,31.9,"Poblado Murohelecho","Brackenwall Village")
master(71,A,2299,1428,84.3,68.3,"Vigilia de Morgan","Morgan’s Vigil")
master(74,A,2941,1427,37.9,30.9,"Puesto del Torio","Thorium Point")
master(75,H,3305,1427,34.8,30.9,"Puesto del Torio","Thorium Point")
master(77,H,10378,1413,44.5,59.2,"Campamento Taurajo","Camp Taurajo")
master(80,nil,16227,1413,63.1,37.2,"Trinquete","Ratchet")

-- Direct outgoing links in Forever 1.60.1.71619. Only with both nodes known.
-- An observation at the origin replaces this entire row, including unavailable links.
J.direct={
  [2]={4,5,6,12,19,71}, [6]={2,7,8,14,16,74}, [8]={6,7,16},
  [21]={11,17,18,20,75}, [74]={6,71}, [75]={21},
}

-- A transition is complete only on the far map. Nil departure means text only.
local function edge(side,from,to,mode,x,y,es,en,opt)
  local e=opt or {}
  e.side,e.from,e.to,e.mode,e.title=side,from,to,mode,T(es,en)
  if x then e.point=point(from,x,y) end
  J.connections[#J.connections+1]=e
end
edge(A,1453,1455,"tram",66.6,34.7,"Distrito de los Enanos · Tranvía a Forjaz","Dwarven District · Tram to Ironforge")
edge(A,1455,1453,"tram",73,50.2,"Ciudad Manitas · Tranvía a Ventormenta","Tinker Town · Tram to Stormwind")
edge(A,1455,1426,"walk",12.3,93.3,"Sal por la puerta suroeste a Dun Morogh","Take the southwest gate to Dun Morogh")
edge(A,1426,1432,"tunnel",84.5,51.4,"Sigue los túneles del Paso Sur hacia Loch Modan","Follow South Gate Pass tunnels to Loch Modan",{
  via={point=point(1426,68.3,54.9),title=T("Baja por la carretera y gira al este hacia la cantera","Follow the road downhill and east to the quarry"),axis="x",sign=1}})
edge(A,1432,1427,"gate",18.2,84,"Valle de los Reyes · Abre la puerta con la llave","Valley of Kings · Unlock the gate with your key",{key=5396})
-- A search area is deliberately NOT a departure point. Never feed these to Arrow or Geo.
edge(nil,1432,1418,"walk",nil,nil,"Baja por la grieta al sur del lago","Descend the gap south of the lake",{
  area={mapId=1432,x=46.7,y=76,pointApprox=true},
  note=T("Hacia Tierras Inhóspitas · Busca la grieta al sureste del Valle de los Reyes","To the Badlands · Look southeast of the Valley of Kings")})
edge(nil,1418,1427,"walk",nil,nil,"Al oeste por el paso al sur de Kargath","Go west through the pass south of Kargath",{
  area={mapId=1418,x=5.8,y=60.4,pointApprox=true},
  danger=true,note=T("Rodea Kargath por el sur y sigue el sendero entre las rocas.","Stay south of Kargath and take the trail between the rocks."),
  via={point=point(1418,53.4,43.4),title=T("Ve al sur hasta el campamento del prospector","Go south to the prospector’s camp"),axis="y",sign=1,minX=41}})
edge(nil,1427,1418,"walk",nil,nil,"Toma la carretera oriental hacia Tierras Inhóspitas","Take the eastern road to the Badlands")
edge(nil,1418,1432,"walk",nil,nil,"Sube por la grieta del norte a Loch Modan","Climb the northern pass to Loch Modan",{
  area={mapId=1418,x=49,y=7.3,pointApprox=true}})
edge(A,1432,1426,"tunnel",21.4,67.3,"Cruza el Paso Sur hacia Dun Morogh","Cross South Gate Pass to Dun Morogh")
edge(A,1426,1455,"walk",nil,nil,"Sube por la carretera de la montaña hasta Forjaz","Follow the mountain road up to Ironforge")
edge(A,1432,1437,"tunnel",nil,nil,"Al norte por los túneles de Dun Algaz a Los Humedales","Go north through Dun Algaz to the Wetlands")
edge(A,1437,1432,"tunnel",nil,nil,"Al sureste por Dun Algaz hasta Loch Modan","Go southeast through Dun Algaz to Loch Modan")
edge(A,1429,1453,"walk",nil,nil,"Carretera noroeste de Villadorada a Ventormenta","Take the northwest road from Goldshire to Stormwind")
edge(A,1453,1429,"walk",nil,nil,"Sal por la puerta principal hacia Elwynn","Leave through the main gate to Elwynn")
edge(H,1454,1411,"walk",nil,nil,"Puerta sur de Orgrimmar a Durotar","South gate of Orgrimmar to Durotar")
edge(H,1411,1454,"walk",nil,nil,"Entra en Orgrimmar por la puerta sur","Enter Orgrimmar through the south gate")
edge(H,1411,1413,"walk",nil,nil,"Cruza el puente al oeste de Cerrotajo","Cross the bridge west of Razor Hill")
edge(H,1458,1420,"walk",nil,nil,"Sube en ascensor y sal hacia las torres","Take the elevator up and exit towards the towers")
edge(H,1420,1458,"walk",nil,nil,"Ruinas de Lordaeron · Baja en ascensor","Ruins of Lordaeron · Take the elevator down")
edge(nil,1445,1413,"walk",nil,nil,"Sigue la carretera oeste a Los Baldíos","Follow the road west to the Barrens")
edge(nil,1413,1441,"walk",nil,nil,"Al sur hasta el Gran Elevador. Baja a Las Mil Agujas.","Head south to the Great Lift and descend to Thousand Needles.",{danger=true})
edge(nil,1441,1446,"walk",nil,nil,"Cruza el Desierto de Sal y sal al sur hacia Gadgetzan","Cross the Shimmering Flats and exit south to Gadgetzan")
edge(A,1453,1439,"boat",21.8,56.9,"Puerto · Barco a Auberdine","Harbor · Boat to Auberdine")
edge(A,1439,1453,"boat",30.5,40.9,"Barco a Ventormenta","Boat to Stormwind")
edge(A,1437,1445,"boat",4.7,63.8,"Menethil · Barco a Theramore","Menethil · Boat to Theramore")
edge(A,1445,1437,"boat",71.7,56.7,"Theramore · Barco a Menethil","Theramore · Boat to Menethil")
edge(A,1439,1437,"boat",32.3,44.1,"Barco a Menethil","Boat to Menethil")
edge(A,1438,1439,"boat",54.8,97.2,"Rut’theran · Barco a Auberdine","Rut’theran · Boat to Auberdine")
edge(A,1439,1438,"boat",33.3,39.8,"Barco a Rut’theran","Boat to Rut’theran")
edge(nil,1434,1413,"boat",25.7,73.1,"Bahía del Botín · Barco a Trinquete","Booty Bay · Boat to Ratchet")
edge(nil,1413,1434,"boat",63.8,38.8,"Trinquete · Barco a Bahía del Botín","Ratchet · Boat to Booty Bay")
edge(H,1420,1411,"zeppelin",60.6,58.9,"Zepelín a Orgrimmar","Zeppelin to Orgrimmar")
edge(H,1411,1420,"zeppelin",51,13.9,"Zepelín a Entrañas","Zeppelin to Undercity")
edge(H,1411,1434,"zeppelin",50.5,12.7,"Zepelín a Grom’gol","Zeppelin to Grom’gol")
edge(H,1434,1411,"zeppelin",31.2,30.4,"Zepelín a Orgrimmar","Zeppelin to Orgrimmar")
edge(H,1420,1434,"zeppelin",61.9,58.9,"Zepelín a Grom’gol","Zeppelin to Grom’gol")
edge(H,1434,1420,"zeppelin",31.5,29.1,"Zepelín a Entrañas","Zeppelin to Undercity")
edge(A,1453,1416,"portal",50,86.9,"Portal a Dalaran","Portal to Dalaran",{optional=true})
edge(A,1416,1453,"portal",12,56.2,"Portal a Ventormenta","Portal to Stormwind",{optional=true})

J.Origins={}
for _,e in ipairs(J.connections) do J.Origins[e.from]=true end
for _,m in pairs(J.masters) do J.Origins[m.point.mapId]=true end
