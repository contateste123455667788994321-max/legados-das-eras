extends SceneTree
# Capturas reais do renderizador Godot, com cenarios de teste controlados.
# Nao altera saves de usuarios: executado apenas em ambiente de CI.
const Main=preload("res://scripts/main.gd")
const World=preload("res://scripts/world.gd")
var game:Node2D
var failures:int=0

func _initialize() -> void:
	call_deferred("_run")

func _capture(name:String,point:Vector2,scale:float) -> void:
	game.zoom=scale
	game._focus_at(point)
	game._refresh_ui()
	game.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img:Image=root.get_texture().get_image()
	if img==null or img.is_empty():
		failures+=1
		push_error("Captura vazia: "+name)
		return
	var path:String="res://visuals/"+name+".png"
	if img.save_png(path)!=OK:
		failures+=1
		push_error("Nao foi possivel salvar "+path)
	else: print("CAPTURA REAL: "+path)

func _run() -> void:
	root.size=Vector2i(1536,864)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://visuals"))
	game=Main.new()
	root.add_child(game)
	await process_frame
	game._enter_world()
	game.set_process(false)
	game.world=World.new()
	game.world.generate_world()
	var w=game.world
	w.save_path="user://visual_test_only.json"
	w.speed=0.0
	w.rng.seed=44712
	w.day=15.0
	w.trees.clear()
	w.wildlife.clear()
	w.beasts.clear()
	w.ancestrals.clear()
	w.swamp_witch.clear()
	w.swamp_spiders.clear()
	for y in range(World.SIZE):
		for x in range(World.WIDTH):
			w.tiles[y][x]="grass" if x<23 else ("snow" if x<31 else ("swamp" if x<38 else "sand"))
	w.river_centers=[12,30]
	w.river_phase=0.0
	w._connect_rivers()
	for i in range(w.towns.size()):
		var town:Dictionary=w.towns[i]
		town["x"]=[6,19,40][i%3]
		town["y"]=7
		town["home_biome"]="grass" if i<2 else "sand"
		town["houses"]=4
		town["house_levels"]=[1,2,1,2]
		town["farms"]=2
		town["campfire"]=true
		town["castle"]=true
		town["castle_level"]=i%3+1
		for person in w.people:
			if int(person["town"])!=int(town["id"]): continue
			person["x"]=float(town["x"])+float(int(person["id"])%3-1)*0.7
			person["y"]=float(town["y"])+1.8+float(int(person["id"])%2)*0.5
	w._prepare_sites()
	for x in [3,5,8,14,16,21,24,27,29,33,36]:
		for y in [3,12]:
			if str(w.tiles[y][x])!="water":
				w._plant_tree(x,y,true)
	w._rebuild_border_cells()
	game.landscape_texture=null
	w.news="Teste visual - construcoes e fronteiras"
	await _capture("01-vila-tribal",Vector2(7,7),2.1)
	# Conferir as duas artes de estrada realmente desenhadas no mapa.
	for town in w.towns:
		if int(town.get("houses",0))>0: town["road_level"]=1
	await _capture("01-vila-ruas-terra",Vector2(7,7),2.1)
	for town in w.towns:
		if int(town.get("houses",0))>0: town["road_level"]=2
	await _capture("01-vila-ruas-pedra",Vector2(7,7),2.1)
	for town in w.towns:
		town["road_level"]=0
	await _capture("02-vila-castelo-nivel2",Vector2(19,7),2.1)
	await _capture("03-vila-deserto-nivel3",Vector2(40,7),2.1)
	for site in w.sites:
		if str(site.get("kind",""))=="waterfall":
			failures+=1
			push_error("Cachoeira decorativa ainda presente")
	w.news="Teste visual - rio sem cachoeira"
	await _capture("04-rio",Vector2(float(w.river_x(5,0))+0.5,5.5),3.0)
	# Verifica o mesmo atlas em repouso e movimento, usando a cena real.
	w.towns.clear()
	w.people.clear()
	w.sites.clear()
	w.border_cells.clear()
	w.trees.clear()
	for y in range(1,18):
		for x in range(1,23): w.tiles[y][x]="grass"
	game.landscape_texture=null
	for i in range(Main.ANIMAL_ROWS.size()):
		var species:String=Main.ANIMAL_ROWS[i]
		var p:=Vector2(3.0+float(i%7)*2.1,4.0+float(i/7)*1.75)
		if not w.spawn_creature(species,p):
			failures+=1
			push_error("Falha ao criar "+species)
	for animal in w.wildlife:
		game.visual_motion[int(animal["id"])]={"moving":false,"phase":0.0,"face":1.0}
	for animal in w.beasts:
		game.visual_motion[int(animal["id"])]={"moving":false,"phase":0.0,"face":1.0}
	# Confirmar que a limpeza remove o cenario sem modificar o topo das silhuetas.
	var original:Image=Main.FAUNA_APPROVED.get_image()
	var cleaned:Image=game._clean_fauna.get_image()
	if original.is_compressed(): original.decompress()
	if cleaned.is_compressed(): cleaned.decompress()
	original.convert(Image.FORMAT_RGBA8)
	cleaned.convert(Image.FORMAT_RGBA8)
	var removed:int=0
	for row in range(Main.ANIMAL_ROWS.size()):
		for col in range(4):
			var visible:int=0
			for y in range(48):
				for x in range(48):
					var pixel:=Vector2i(col*48+x,row*48+y)
					var old:Color=original.get_pixelv(pixel)
					var current:Color=cleaned.get_pixelv(pixel)
					if current.a>0.1: visible+=1
					if old.a>0.1 and current.a<0.1: removed+=1
					if y<34 and old!=current:
						failures+=1
						push_error("Limpeza alterou o corpo de "+Main.ANIMAL_ROWS[row])
			if visible<20:
				failures+=1
				push_error("Sprite vazio apos limpeza")
	if removed<100:
		failures+=1
		push_error("Limpeza nao removeu residuos do atlas")
	w.news="Teste visual - fauna em repouso"
	await _capture("05-fauna-parada",Vector2(10,7.5),1.45)
	w.speed=1.0
	for group in [w.wildlife,w.beasts]:
		for animal in group:
			game.visual_motion[int(animal["id"])]={"moving":true,"phase":PI/2.0,"face":1.0}
	w.news="Teste visual - fauna usando quadro de caminhada"
	await _capture("06-fauna-andando",Vector2(10,7.5),1.45)
	# Impedir regressao: camelo nao pode ficar fixo nem usar quadro menor;
	# tartaruga nao pode usar o quadro de cor diferente.
	for species in Main.ANIMAL_ROWS:
		if species=="bat": continue
		var frames:Array[int]=[]
		for cycle in range(4):
			var frame:int=game._fauna_walk_frame(species,cycle,true)
			if not frames.has(frame): frames.append(frame)
		if frames.size()<3 or (species=="camel" and frames.has(3)) or (species=="turtle" and frames.has(2)):
			failures+=1
			push_error("Ciclo de caminhada invalido: "+species)
		if game._fauna_walk_frame(species,2,false)!=0:
			failures+=1
			push_error("Quadro de repouso invalido: "+species)
	for cycle in [2,3]:
		for group in [w.wildlife,w.beasts]:
			for animal in group:
				game.visual_motion[int(animal["id"])]= {"moving":true,"phase":float(cycle)*PI/2.0,"face":1.0}
		await _capture("06-fauna-passo-"+str(cycle),Vector2(10,7.5),1.45)
	# Capturar todas as poses de asas e confirmar que o ciclo nao fica parado.
	for species in ["crow","bat"]:
		var frames:Array[int]=[]
		for i in range(40):
			var pose:int=game._fauna_flight_frame(species,float(i)/60.0)
			if not frames.has(pose): frames.append(pose)
		if frames.size()!=4:
			failures+=1
			push_error("Ciclo de voo incompleto: "+species)
	for animal in w.wildlife:
		if str(animal["species"]) in ["crow","bat"]: animal["flight_height"]=0.85
	for i in range(4):
		w.swamp_clock=float(i)*0.08
		await _capture("06-voo-"+str(i),Vector2(10,7.5),1.45)
	w.wildlife.clear()
	w.beasts.clear()
	w.speed=0.0
	w.spawn_creature("witch",Vector2(6.5,7))
	w.spawn_creature("golem",Vector2(9.5,7))
	w.spawn_creature("fenrir",Vector2(12.5,7))
	for i in range(3):
		w.swamp_spiders.append({"id":w.new_id(),"x":5.4+float(i)*1.0,"y":7.8,"emerge":0.0,"health":50.0})
	w.news="Teste visual - ancestrais, bruxa e aranhas"
	await _capture("07-ancestrais",Vector2(9.5,7),2.7)
	# Nenhuma mancha azul de chao pode sobreviver ao preparo dos quatro quadros.
	var golem_atlas:Image=game._golem_art.get_image()
	for frame in range(4):
		for y in range(53,64):
			for x in range(64):
				var c:Color=golem_atlas.get_pixel(frame*64+x,y)
				if c.a>0.08 and c.g>c.r*1.08 and c.b>c.r*1.03 and c.g>0.14:
					push_error("Faixa azul de chao no golem: quadro "+str(frame))
					quit(1)
					return
	# Fotos do golem realmente deitado, erguendo o corpo e em pe.
	await _capture("07-golem-deitado",Vector2(9.5,7),2.7)
	if w.ancestrals.has("golem"):
		w.ancestrals["golem"]["target_town"]=1
		w.ancestrals["golem"]["wake_until"]=w.swamp_clock+0.45
	await _capture("07-golem-levantando",Vector2(9.5,7),2.7)
	if w.ancestrals.has("golem"):
		w.ancestrals["golem"]["wake_until"]=0.0
	await _capture("07-golem-em-pe",Vector2(9.5,7),2.7)

	# Registrar poses de movimento e repouso sem alterar a simulacao do jogador.
	w.speed=1.0
	game.witch_visual={"moving":true,"phase":PI/2.0,"face":1.0}
	if w.ancestrals.has("golem"):
		w.ancestrals["golem"]["moving"]=true
		w.ancestrals["golem"]["walk_phase"]=PI/2.0
	await _capture("07-ancestrais-andando",Vector2(9.5,7),2.7)
	w.speed=0.0
	game.witch_visual.clear()
	# Cena controlada: margem real, arvores, casas, fogo e animal nadando.
	w.ancestrals.clear()
	w.swamp_witch.clear()
	w.swamp_spiders.clear()
	w.wildlife.clear()
	w.beasts.clear()
	w.trees.clear()
	w.sites.clear()
	for y in range(2,16):
		for x in range(25,44):
			w.tiles[y][x]="swamp"
	for y in range(7,13):
		for x in range(28,41):
			if (Vector2(float(x),float(y))-Vector2(34,9.5)).length()<5.7:
				w.tiles[y][x]="water"
	for x in [29,32,35,38]:
		w._plant_tree(x,6,true)
		w.trees[w.tree_key(x,6)]["oy"]=0.20
	w.make_town("Brejo de Teste",34,4,false)
	var village:Dictionary=w.towns.back()
	village["home_biome"]="swamp"
	village["houses"]=2
	village["house_levels"]=[1,2]
	village["campfire"]=true
	w.sites.append({"kind":"campfire","x":34.0,"y":6.30,"town":village["id"]})
	w.spawn_creature("duck",Vector2(34,8))
	w._rebuild_border_cells()
	game.landscape_texture=null
	w.swamp_clock=1.25
	w.news="Teste visual - reflexos e ondulacoes na agua"
	await _capture("08-reflexos-pantano",Vector2(34.5,7.5),2.1)
	w.swamp_clock=2.10
	await _capture("09-reflexos-em-movimento",Vector2(34.5,7.5),2.1)
	print("Capturas de renderizador concluidas: ",failures)
	quit(0 if failures==0 else 1)
