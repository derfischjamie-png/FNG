package states;

import backend.WeekData;
import backend.Highscore;
import backend.Song;

import objects.HealthIcon;
import objects.MusicPlayer;

import options.GameplayChangersSubstate;
import substates.ResetScoreSubState;

import flixel.math.FlxMath;
import flixel.util.FlxDestroyUtil;
import flixel.util.FlxSpriteUtil;
import flixel.graphics.FlxGraphic;

import openfl.utils.Assets;

import haxe.Json;

class FreeplayState extends MusicBeatState
{
	var songs:Array<SongMetadata> = [];

	var selector:FlxText;
	private static var curSelected:Int = 0;
	var lerpSelected:Float = 0;
	var curDifficulty:Int = -1;
	private static var lastDifficultyName:String = Difficulty.getDefault();
	static var openedOnce:Bool = false;

	var scoreBG:FlxSprite;
	var scoreText:FlxText;
	var diffText:FlxText;
	var lerpScore:Int = 0;
	var lerpRating:Float = 0;
	var intendedScore:Int = 0;
	var intendedRating:Float = 0;
	var intendedMisses:Int = -1;

	private var curPlaying:Bool = false;

	// ---- new layout (visual only) ----
	var songTexts:Array<FlxText> = [];
	var weekTexts:Map<Int, FlxText> = [];
	var weekPosLerp:Map<Int, Float> = [];
	var weekOrder:Array<Int> = [];              // indices into WeekData.weeksList, in display order
	var weekSongs:Map<Int, Array<Int>> = [];    // week index -> indices into songs
	var weekLastSong:Map<Int, Int> = [];
	var lerpCenterWeek:Float = 0;
	var lerpSongPos:Float = 0;
	var listFade:Float = 1;
	var reorderMode:Bool = false;
	var reorderText:FlxText;
	var reorderHint:FlxText;

	var weekArrowL:FlxSprite;
	var weekArrowR:FlxSprite;
	var diffArrowL:FlxSprite;
	var diffArrowR:FlxSprite;
	var diffHint:FlxText;

	var thumbBG:FlxSprite;
	var thumb:FlxSprite;
	var thumbPlaceholder:FlxSprite;
	var thumbCache:Map<String, FlxGraphic> = [];
	var thumbBoxX:Float;
	var thumbBoxY:Float;
	var thumbBoxSize:Float;

	var bg:FlxSprite;
	var intendedColor:Int;

	var missingTextBG:FlxSprite;
	var missingText:FlxText;

	var bottomString:String;
	var bottomText:FlxText;
	var bottomBG:FlxSprite;

	var player:MusicPlayer;

	override function create()
	{
		//Paths.clearStoredMemory();
		//Paths.clearUnusedMemory();
		
		persistentUpdate = true;
		PlayState.isStoryMode = false;
		WeekData.reloadWeekFiles(false);

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("In the Menus", null);
		#end

		if(WeekData.weeksList.length < 1)
		{
			FlxTransitionableState.skipNextTransIn = true;
			persistentUpdate = false;
			MusicBeatState.switchState(new states.ErrorState("NO WEEKS ADDED FOR FREEPLAY\n\nPress ACCEPT to go to the Week Editor Menu.\nPress BACK to return to Main Menu.",
				function() MusicBeatState.switchState(new states.editors.WeekEditorState()),
				function() MusicBeatState.switchState(new states.MainMenuState())));
			return;
		}

		for (i in 0...WeekData.weeksList.length)
		{
			if(weekIsLocked(WeekData.weeksList[i])) continue;

			var leWeek:WeekData = WeekData.weeksLoaded.get(WeekData.weeksList[i]);
			var leSongs:Array<String> = [];
			var leChars:Array<String> = [];

			for (j in 0...leWeek.songs.length)
			{
				leSongs.push(leWeek.songs[j][0]);
				leChars.push(leWeek.songs[j][1]);
			}

			WeekData.setDirectoryFromWeek(leWeek);
			for (song in leWeek.songs)
			{
				var colors:Array<Int> = song[2];
				if(colors == null || colors.length < 3)
				{
					colors = [146, 113, 253];
				}
				addSong(song[0], i, song[1], FlxColor.fromRGB(colors[0], colors[1], colors[2]));
			}
		}
		Mods.loadTopMod();

		buildWeekData();

		// first time opening Freeplay: start at the leftmost week of the (custom) week order
		if (!openedOnce)
		{
			openedOnce = true;
			curSelected = weekSongs.get(weekOrder[0])[0];
		}

		var W:Float = FlxG.width;
		var H:Float = FlxG.height;

		// Background: the normal freeplay background, only visible in the slanted area on the left
		var slantTopX:Float = W * 0.406;
		var slantBottomX:Float = W * 0.216;
		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		add(bg);
		bg.x = ((slantTopX + slantBottomX) / 4) - bg.width / 2; // image center = center of the red area
		bg.y = (H - bg.height) / 2;

		var blackSide:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawPolygon(blackSide, [FlxPoint.get(slantTopX, 0), FlxPoint.get(W, 0), FlxPoint.get(W, H), FlxPoint.get(slantBottomX, H)], FlxColor.BLACK);
		blackSide.antialiasing = ClientPrefs.data.antialiasing;
		add(blackSide);

		// Week row (top)
		var font:String = Paths.font("vcr.ttf");
		for (w in weekOrder)
		{
			var wt:FlxText = new FlxText(0, 0, 0, weekDisplayName(w), 64);
			wt.setFormat(font, 64, FlxColor.WHITE, CENTER);
			wt.antialiasing = ClientPrefs.data.antialiasing;
			weekTexts.set(w, wt);
			weekPosLerp.set(w, weekOrder.indexOf(w));
			add(wt);
		}
		weekArrowL = makeTriangle(false);
		weekArrowR = makeTriangle(true);
		weekArrowL.setPosition(W * 0.41 - weekArrowL.width / 2, H * 0.125 - weekArrowL.height / 2);
		weekArrowR.setPosition(W * 0.955 - weekArrowR.width / 2, H * 0.125 - weekArrowR.height / 2);
		add(weekArrowL);
		add(weekArrowR);

		// Thumbnail box
		thumbBoxSize = Math.round(H * 0.34);
		thumbBoxX = Math.round(W * 0.462 - thumbBoxSize / 2);
		thumbBoxY = Math.round(H * 0.495 - thumbBoxSize / 2);
		thumbBG = new FlxSprite(thumbBoxX, thumbBoxY).makeGraphic(Std.int(thumbBoxSize), Std.int(thumbBoxSize), FlxColor.BLACK);
		add(thumbBG);
		thumbPlaceholder = makeCameraIcon();
		thumbPlaceholder.setPosition(thumbBoxX + (thumbBoxSize - thumbPlaceholder.width) / 2, thumbBoxY + (thumbBoxSize - thumbPlaceholder.height) / 2);
		add(thumbPlaceholder);
		thumb = new FlxSprite(thumbBoxX, thumbBoxY);
		thumb.antialiasing = ClientPrefs.data.antialiasing;
		thumb.visible = false;
		add(thumb);

		// Song list (right side)
		for (i in 0...songs.length)
		{
			var st:FlxText = new FlxText(0, 0, 0, songs[i].songName, 72);
			st.setFormat(font, 72, FlxColor.WHITE, CENTER);
			st.antialiasing = ClientPrefs.data.antialiasing;
			st.visible = st.active = false;
			songTexts.push(st);
			add(st);
		}
		WeekData.setDirectoryFromWeek();

		// Personal best (small, under the thumbnail). scoreBG is kept (invisible) because the MusicPlayer toggles it.
		scoreText = new FlxText(0, thumbBoxY + thumbBoxSize + 22, 0, "", 20);
		scoreText.setFormat(font, 20, 0xFFB0B0B0, CENTER);

		scoreBG = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF000000);
		scoreBG.alpha = 0;
		add(scoreBG);

		// Difficulty row (bottom)
		diffHint = new FlxText(0, H * 0.78, 0, "(Shift + Arrow keys)", 20);
		diffHint.setFormat(font, 20, FlxColor.WHITE, CENTER);
		add(diffHint);

		diffText = new FlxText(0, H * 0.84, 0, "", 56);
		diffText.setFormat(font, 56, FlxColor.YELLOW, CENTER);
		diffText.antialiasing = ClientPrefs.data.antialiasing;
		add(diffText);

		diffArrowL = makeTriangle(false);
		diffArrowR = makeTriangle(true);
		add(diffArrowL);
		add(diffArrowR);

		add(scoreText);

		// Week arrangement mode (key 8)
		reorderHint = new FlxText(18, 14, 0, "[8] Arrange weeks", 18);
		reorderHint.setFormat(font, 18, 0xFFFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		reorderHint.alpha = 0.7;
		add(reorderHint);

		reorderText = new FlxText(18, 14, Std.int(W * 0.38), "ARRANGE WEEKS\nLEFT / RIGHT: move the selected week\nENTER or 8: save and exit", 22);
		reorderText.setFormat(font, 22, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		reorderText.visible = false;
		add(reorderText);

		missingTextBG = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		missingTextBG.alpha = 0.6;
		missingTextBG.visible = false;
		add(missingTextBG);
		
		missingText = new FlxText(50, 0, FlxG.width - 100, '', 24);
		missingText.setFormat(Paths.font("vcr.ttf"), 24, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		missingText.scrollFactor.set();
		missingText.visible = false;
		add(missingText);

		if(curSelected >= songs.length) curSelected = 0;
		bg.color = songs[curSelected].color;
		intendedColor = bg.color;
		lerpSelected = curSelected;

		curDifficulty = Math.round(Math.max(0, Difficulty.defaultList.indexOf(lastDifficultyName)));

		bottomBG = new FlxSprite(0, FlxG.height - 26).makeGraphic(FlxG.width, 26, 0xFF000000);
		bottomBG.alpha = 0.6;
		add(bottomBG);

		var leText:String = Language.getPhrase("freeplay_tip", "Press SPACE to listen to the Song / Press CTRL to open the Gameplay Changers Menu / Press RESET to Reset your Score and Accuracy.");
		bottomString = leText;
		var size:Int = 16;
		bottomText = new FlxText(bottomBG.x, bottomBG.y + 4, FlxG.width, leText, size);
		bottomText.setFormat(Paths.font("vcr.ttf"), size, FlxColor.WHITE, CENTER);
		bottomText.scrollFactor.set();
		add(bottomText);
		
		player = new MusicPlayer(this);
		add(player);
		
		changeSelection();
		lerpSongPos = weekSongs.get(songs[curSelected].week).indexOf(curSelected);
		lerpCenterWeek = weekOrder.indexOf(songs[curSelected].week);
		updateTexts();
		super.create();
	}

	override function closeSubState()
	{
		changeSelection(0, false);
		persistentUpdate = true;
		super.closeSubState();
	}

	public function addSong(songName:String, weekNum:Int, songCharacter:String, color:Int)
	{
		songs.push(new SongMetadata(songName, weekNum, songCharacter, color));
	}

	function weekIsLocked(name:String):Bool
	{
		var leWeek:WeekData = WeekData.weeksLoaded.get(name);
		return (!leWeek.startUnlocked && leWeek.weekBefore.length > 0 && (!StoryMenuState.weekCompleted.exists(leWeek.weekBefore) || !StoryMenuState.weekCompleted.get(leWeek.weekBefore)));
	}

	var instPlaying:Int = -1;
	public static var vocals:FlxSound = null;
	public static var opponentVocals:FlxSound = null;
	var holdTime:Float = 0;

	var stopMusicPlay:Bool = false;
	override function update(elapsed:Float)
	{
		if(WeekData.weeksList.length < 1)
			return;

		if (FlxG.sound.music.volume < 0.7)
			FlxG.sound.music.volume += 0.5 * elapsed;

		lerpScore = Math.floor(FlxMath.lerp(intendedScore, lerpScore, Math.exp(-elapsed * 24)));
		lerpRating = FlxMath.lerp(intendedRating, lerpRating, Math.exp(-elapsed * 12));

		if (Math.abs(lerpScore - intendedScore) <= 10)
			lerpScore = intendedScore;
		if (Math.abs(lerpRating - intendedRating) <= 0.01)
			lerpRating = intendedRating;

		var ratingSplit:Array<String> = Std.string(CoolUtil.floorDecimal(lerpRating * 100, 2)).split('.');
		if(ratingSplit.length < 2) //No decimals, add an empty space
			ratingSplit.push('');
		
		while(ratingSplit[1].length < 2) //Less than 2 decimals in it, add decimals then
			ratingSplit[1] += '0';

		var shiftHeld:Bool = FlxG.keys.pressed.SHIFT;

		if (FlxG.keys.justPressed.EIGHT && !player.playingMusic)
		{
			toggleReorderMode();
		}

		if (reorderMode)
		{
			if (controls.UI_LEFT_P) moveWeek(-1);
			if (controls.UI_RIGHT_P) moveWeek(1);
			if (controls.ACCEPT || controls.BACK) toggleReorderMode();
			updateTexts(elapsed);
			super.update(elapsed);
			return;
		}

		if (!player.playingMusic)
		{
			scoreText.text = Language.getPhrase('personal_best', 'PERSONAL BEST: {1} ({2}%)', [lerpScore, ratingSplit.join('.')]) + '\nMISSES: ' + (intendedMisses < 0 ? 'N/A' : Std.string(intendedMisses));
			positionHighscore();
			
			if(songs.length > 1)
			{
				var list:Array<Int> = weekSongs.get(songs[curSelected].week);
				if(FlxG.keys.justPressed.HOME)
				{
					curSelected = list[0];
					changeSelection();
					holdTime = 0;
				}
				else if(FlxG.keys.justPressed.END)
				{
					curSelected = list[list.length - 1];
					changeSelection();
					holdTime = 0;
				}

				if (!shiftHeld)
				{
					if (controls.UI_UP_P)
					{
						changeSong(-1);
						holdTime = 0;
					}
					if (controls.UI_DOWN_P)
					{
						changeSong(1);
						holdTime = 0;
					}

					if(controls.UI_DOWN || controls.UI_UP)
					{
						var checkLastHold:Int = Math.floor((holdTime - 0.5) * 10);
						holdTime += elapsed;
						var checkNewHold:Int = Math.floor((holdTime - 0.5) * 10);

						if(holdTime > 0.5 && checkNewHold - checkLastHold > 0)
							changeSong((checkNewHold - checkLastHold) * (controls.UI_UP ? -1 : 1));
					}

					if(FlxG.mouse.wheel != 0)
					{
						changeSong(-FlxG.mouse.wheel, false);
						FlxG.sound.play(Paths.sound('scrollMenu'), 0.2);
					}
				}
			}

			if (shiftHeld)
			{
				// Shift + Arrow keys: change difficulty
				if (controls.UI_LEFT_P || controls.UI_UP_P)
				{
					changeDiff(-1);
					_updateSongLastDifficulty();
				}
				else if (controls.UI_RIGHT_P || controls.UI_DOWN_P)
				{
					changeDiff(1);
					_updateSongLastDifficulty();
				}
			}
			else
			{
				// Arrow keys: change week
				if (controls.UI_LEFT_P) changeWeek(-1);
				else if (controls.UI_RIGHT_P) changeWeek(1);
			}
		}

		if (controls.BACK)
		{
			if (player.playingMusic)
			{
				FlxG.sound.music.stop();
				destroyFreeplayVocals();
				FlxG.sound.music.volume = 0;
				instPlaying = -1;

				player.playingMusic = false;
				player.switchPlayMusic();

				FlxG.sound.playMusic(Paths.music('freakyMenu'), 0);
				FlxTween.tween(FlxG.sound.music, {volume: 1}, 1);
			}
			else 
			{
				persistentUpdate = false;
				FlxG.sound.play(Paths.sound('cancelMenu'));
				MusicBeatState.switchState(new MainMenuState());
			}
		}

		if(FlxG.keys.justPressed.CONTROL && !player.playingMusic)
		{
			persistentUpdate = false;
			openSubState(new GameplayChangersSubstate());
		}
		else if(FlxG.keys.justPressed.SPACE)
		{
			if(instPlaying != curSelected && !player.playingMusic)
			{
				destroyFreeplayVocals();
				FlxG.sound.music.volume = 0;

				Mods.currentModDirectory = songs[curSelected].folder;
				var poop:String = Highscore.formatSong(songs[curSelected].songName.toLowerCase(), curDifficulty);
				Song.loadFromJson(poop, songs[curSelected].songName.toLowerCase());
				if (PlayState.SONG.needsVoices)
				{
					vocals = new FlxSound();
					try
					{
						var playerVocals:String = getVocalFromCharacter(PlayState.SONG.player1);
						var loadedVocals = Paths.voices(PlayState.SONG.song, (playerVocals != null && playerVocals.length > 0) ? playerVocals : 'Player');
						if(loadedVocals == null) loadedVocals = Paths.voices(PlayState.SONG.song);
						
						if(loadedVocals != null && loadedVocals.length > 0)
						{
							vocals.loadEmbedded(loadedVocals);
							FlxG.sound.list.add(vocals);
							vocals.persist = vocals.looped = true;
							vocals.volume = 0.8;
							vocals.play();
							vocals.pause();
						}
						else vocals = FlxDestroyUtil.destroy(vocals);
					}
					catch(e:Dynamic)
					{
						vocals = FlxDestroyUtil.destroy(vocals);
					}
					
					opponentVocals = new FlxSound();
					try
					{
						//trace('please work...');
						var oppVocals:String = getVocalFromCharacter(PlayState.SONG.player2);
						var loadedVocals = Paths.voices(PlayState.SONG.song, (oppVocals != null && oppVocals.length > 0) ? oppVocals : 'Opponent');
						
						if(loadedVocals != null && loadedVocals.length > 0)
						{
							opponentVocals.loadEmbedded(loadedVocals);
							FlxG.sound.list.add(opponentVocals);
							opponentVocals.persist = opponentVocals.looped = true;
							opponentVocals.volume = 0.8;
							opponentVocals.play();
							opponentVocals.pause();
							//trace('yaaay!!');
						}
						else opponentVocals = FlxDestroyUtil.destroy(opponentVocals);
					}
					catch(e:Dynamic)
					{
						//trace('FUUUCK');
						opponentVocals = FlxDestroyUtil.destroy(opponentVocals);
					}
				}

				FlxG.sound.playMusic(Paths.inst(PlayState.SONG.song), 0.8);
				FlxG.sound.music.pause();
				instPlaying = curSelected;

				player.playingMusic = true;
				player.curTime = 0;
				player.switchPlayMusic();
				player.pauseOrResume(true);
			}
			else if (instPlaying == curSelected && player.playingMusic)
			{
				player.pauseOrResume(!player.playing);
			}
		}
		else if (controls.ACCEPT && !player.playingMusic)
		{
			persistentUpdate = false;
			var songLowercase:String = Paths.formatToSongPath(songs[curSelected].songName);
			var poop:String = Highscore.formatSong(songLowercase, curDifficulty);

			try
			{
				Song.loadFromJson(poop, songLowercase);
				PlayState.isStoryMode = false;
				PlayState.storyDifficulty = curDifficulty;

				trace('CURRENT WEEK: ' + WeekData.getWeekFileName());
			}
			catch(e:haxe.Exception)
			{
				trace('ERROR! ${e.message}');

				var errorStr:String = e.message;
				if(errorStr.contains('There is no TEXT asset with an ID of')) errorStr = 'Missing file: ' + errorStr.substring(errorStr.indexOf(songLowercase), errorStr.length-1); //Missing chart
				else errorStr += '\n\n' + e.stack;

				missingText.text = 'ERROR WHILE LOADING CHART:\n$errorStr';
				missingText.screenCenter(Y);
				missingText.visible = true;
				missingTextBG.visible = true;
				FlxG.sound.play(Paths.sound('cancelMenu'));

				updateTexts(elapsed);
				super.update(elapsed);
				return;
			}

			@:privateAccess
			if(PlayState._lastLoadedModDirectory != Mods.currentModDirectory)
			{
				trace('CHANGED MOD DIRECTORY, RELOADING STUFF');
				Paths.freeGraphicsFromMemory();
			}
			LoadingState.prepareToSong();
			LoadingState.loadAndSwitchState(new PlayState());
			#if !SHOW_LOADING_SCREEN FlxG.sound.music.stop(); #end
			stopMusicPlay = true;

			destroyFreeplayVocals();
			#if (MODS_ALLOWED && DISCORD_ALLOWED)
			DiscordClient.loadModRPC();
			#end
		}
		else if(controls.RESET && !player.playingMusic)
		{
			persistentUpdate = false;
			openSubState(new ResetScoreSubState(songs[curSelected].songName, curDifficulty, songs[curSelected].songCharacter));
			FlxG.sound.play(Paths.sound('scrollMenu'));
		}

		updateTexts(elapsed);
		super.update(elapsed);
	}
	
	function getVocalFromCharacter(char:String)
	{
		try
		{
			var path:String = Paths.getPath('characters/$char.json', TEXT);
			#if MODS_ALLOWED
			var character:Dynamic = Json.parse(File.getContent(path));
			#else
			var character:Dynamic = Json.parse(Assets.getText(path));
			#end
			return character.vocals_file;
		}
		catch (e:Dynamic) {}
		return null;
	}

	public static function destroyFreeplayVocals() {
		if(vocals != null) vocals.stop();
		vocals = FlxDestroyUtil.destroy(vocals);

		if(opponentVocals != null) opponentVocals.stop();
		opponentVocals = FlxDestroyUtil.destroy(opponentVocals);
	}

	function changeDiff(change:Int = 0)
	{
		if (player.playingMusic)
			return;

		curDifficulty = FlxMath.wrap(curDifficulty + change, 0, Difficulty.list.length-1);
		#if !switch
		intendedScore = Highscore.getScore(songs[curSelected].songName, curDifficulty);
		intendedRating = Highscore.getRating(songs[curSelected].songName, curDifficulty);
		intendedMisses = Highscore.getMisses(songs[curSelected].songName, curDifficulty);
		#end

		lastDifficultyName = Difficulty.getString(curDifficulty, false);
		var displayDiff:String = Difficulty.getString(curDifficulty);
		diffText.text = displayDiff;
		var diffKey:String = Difficulty.getString(curDifficulty, false).toLowerCase();
		var diffColor:FlxColor = FlxColor.WHITE;
		if (diffKey == 'easy') diffColor = 0xFF00FF00;
		else if (diffKey == 'normal') diffColor = FlxColor.YELLOW;
		else if (diffKey == 'hard') diffColor = 0xFFFF0000;
		if (diffText.color != diffColor) diffText.color = diffColor;

		positionHighscore();
		missingText.visible = false;
		missingTextBG.visible = false;
	}

	function changeSelection(change:Int = 0, playSound:Bool = true)
	{
		if (player.playingMusic)
			return;

		curSelected = FlxMath.wrap(curSelected + change, 0, songs.length-1);
		_updateSongLastDifficulty();
		if(playSound) FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);

		var newColor:Int = songs[curSelected].color;
		if(newColor != intendedColor)
		{
			intendedColor = newColor;
			FlxTween.cancelTweensOf(bg);
			FlxTween.color(bg, 1, bg.color, intendedColor);
		}

		weekLastSong.set(songs[curSelected].week, curSelected);
		
		Mods.currentModDirectory = songs[curSelected].folder;
		updateThumbnail();
		PlayState.storyWeek = songs[curSelected].week;
		Difficulty.loadFromWeek();
		filterDifficultiesForSong(songs[curSelected]);
		
		var savedDiff:String = songs[curSelected].lastDifficulty;
		var lastDiff:Int = Difficulty.list.indexOf(lastDifficultyName);
		if(savedDiff != null && !Difficulty.list.contains(savedDiff) && Difficulty.list.contains(savedDiff))
			curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(savedDiff)));
		else if(lastDiff > -1)
			curDifficulty = lastDiff;
		else if(Difficulty.list.contains(Difficulty.getDefault()))
			curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
		else
			curDifficulty = 0;

		changeDiff();
		_updateSongLastDifficulty();
	}

	// Only keep the difficulties of the week for which this song really has a chart file
	function chartExists(song:SongMetadata, diffIndex:Int):Bool
	{
		var folder:String = Paths.formatToSongPath(song.songName);
		var file:String = Highscore.formatSong(song.songName, diffIndex);
		var path:String = Paths.json('$folder/$file');
		#if MODS_ALLOWED
		if (FileSystem.exists(path)) return true;
		#end
		return Assets.exists(path);
	}

	function filterDifficultiesForSong(song:SongMetadata)
	{
		var kept:Array<String> = [];
		for (i in 0...Difficulty.list.length)
			if (chartExists(song, i)) kept.push(Difficulty.list[i]);
		if (kept.length > 0) Difficulty.list = kept;
	}

	inline private function _updateSongLastDifficulty()
		songs[curSelected].lastDifficulty = Difficulty.getString(curDifficulty, false);

	private function positionHighscore()
	{
		scoreText.x = thumbBoxX + (thumbBoxSize - scoreText.width) / 2;

		var centerX:Float = FlxG.width * 0.443;
		diffText.x = centerX - diffText.width / 2;
		diffText.y = FlxG.height * 0.904 - diffText.height / 2;
		diffHint.x = centerX - diffHint.width / 2;
		diffHint.y = diffText.y - diffHint.height - 14;

		var cy:Float = diffText.y + diffText.height / 2;
		diffArrowL.setPosition(diffText.x - 34 - diffArrowL.width, cy - diffArrowL.height / 2);
		diffArrowR.setPosition(diffText.x + diffText.width + 34, cy - diffArrowR.height / 2);

		var showDiff:Bool = diffText.visible && Difficulty.list.length > 1;
		diffArrowL.visible = diffArrowR.visible = diffHint.visible = showDiff;
	}

	var _lastVisibles:Array<Int> = [];
	public function updateTexts(elapsed:Float = 0.0)
	{
		var curWeek:Int = songs[curSelected].week;
		var list:Array<Int> = weekSongs.get(curWeek);
		lerpSelected = curSelected;
		lerpCenterWeek = FlxMath.lerp(weekOrder.indexOf(curWeek), lerpCenterWeek, Math.exp(-elapsed * 10));
		lerpSongPos = FlxMath.lerp(list.indexOf(curSelected), lerpSongPos, Math.exp(-elapsed * 10));
		listFade = FlxMath.lerp(1, listFade, Math.exp(-elapsed * 9));
		if (1 - listFade < 0.01) listFade = 1;

		var W:Float = FlxG.width;
		var H:Float = FlxG.height;
		var showUI:Bool = !player.playingMusic;

		// ---- weeks (top row) ----
		for (i in 0...weekOrder.length)
		{
			var w:Int = weekOrder[i];
			var wt:FlxText = weekTexts.get(w);
			weekPosLerp.set(w, FlxMath.lerp(i, weekPosLerp.get(w), Math.exp(-elapsed * 10)));
			var d:Float = weekPosLerp.get(w) - lerpCenterWeek;
			var ad:Float = Math.abs(d);
			wt.visible = showUI && ad < 2.2;
			if (!wt.visible) continue;

			var s:Float = 1 - 0.5 * Math.min(ad, 1);
			var maxW:Float = 330 - 130 * Math.min(ad, 1);
			if (wt.width * s > maxW) s = maxW / wt.width;
			wt.scale.set(s, s);
			wt.x = (W * 0.686 + d * W * 0.185) - wt.width / 2;
			wt.y = (H * 0.125) - wt.height / 2;
			wt.alpha = (ad < 1.2 ? 1 : Math.max(0, 1 - (ad - 1.2))) * (1 - 0.45 * Math.min(ad, 1));
			var wc:FlxColor = (reorderMode && w == curWeek) ? FlxColor.YELLOW : FlxColor.WHITE;
			if (wt.color != wc) wt.color = wc;
		}
		weekArrowL.visible = weekArrowR.visible = showUI && weekOrder.length > 1;

		// ---- songs (right side list) ----
		for (i in _lastVisibles)
			songTexts[i].visible = songTexts[i].active = false;
		_lastVisibles = [];

		for (k in 0...list.length)
		{
			var idx:Int = list[k];
			var d:Float = k - lerpSongPos;
			var ad:Float = Math.abs(d);
			if (ad > 3) continue;

			var st:FlxText = songTexts[idx];
			st.visible = st.active = true;
			var s:Float = ad < 1 ? 1 - 0.5 * ad : 0.5 - 0.14 * Math.min(1, ad - 1);
			if (st.width > 430) s *= 430 / st.width;
			st.scale.set(s, s);
			st.x = (W * 0.74 + 80 * Math.pow(Math.min(ad, 3), 0.7) + (1 - listFade) * 70) - st.width / 2;
			st.y = (H * 0.5 + d * 92) - st.height / 2;
			st.alpha = Math.max(0, Math.min(1, 3 - ad)) * (1 - 0.45 * Math.min(1, ad * 1.6)) * listFade;
			_lastVisibles.push(idx);
		}

	}

	// ---------------------------------------------------------------------
	// Layout helpers (visual only)
	// ---------------------------------------------------------------------
	function buildWeekData()
	{
		weekSongs = new Map();
		var defaultOrder:Array<Int> = [];
		for (i in 0...songs.length)
		{
			var w:Int = songs[i].week;
			if (!weekSongs.exists(w))
			{
				weekSongs.set(w, []);
				defaultOrder.push(w);
			}
			weekSongs.get(w).push(i);
		}

		weekOrder = [];
		var saved:Array<String> = FlxG.save.data.freeplayWeekOrder;
		if (saved != null)
		{
			for (name in saved)
			{
				var idx:Int = WeekData.weeksList.indexOf(name);
				if (idx >= 0 && weekSongs.exists(idx) && !weekOrder.contains(idx))
					weekOrder.push(idx);
			}
		}
		for (w in defaultOrder)
			if (!weekOrder.contains(w)) weekOrder.push(w);
	}

	function weekDisplayName(w:Int):String
		return WeekData.weeksList[w].replace('-', ' ');

	function makeTriangle(right:Bool):FlxSprite
	{
		var w:Int = 40;
		var h:Int = 58;
		var pad:Int = 8;
		var spr:FlxSprite = new FlxSprite().makeGraphic(w + pad * 2, h + pad * 2, FlxColor.TRANSPARENT, true);
		var pts:Array<FlxPoint> = right
			? [FlxPoint.get(pad, pad), FlxPoint.get(pad + w, pad + h / 2), FlxPoint.get(pad, pad + h)]
			: [FlxPoint.get(pad + w, pad), FlxPoint.get(pad, pad + h / 2), FlxPoint.get(pad + w, pad + h)];
		FlxSpriteUtil.drawPolygon(spr, pts, FlxColor.TRANSPARENT, {thickness: 6, color: FlxColor.WHITE});
		spr.antialiasing = ClientPrefs.data.antialiasing;
		return spr;
	}

	function makeCameraIcon():FlxSprite
	{
		var spr:FlxSprite = new FlxSprite().makeGraphic(130, 104, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawRoundRect(spr, 4, 22, 122, 78, 22, 22, FlxColor.TRANSPARENT, {thickness: 8, color: 0xFF444444});
		FlxSpriteUtil.drawRoundRect(spr, 38, 6, 40, 24, 10, 10, FlxColor.TRANSPARENT, {thickness: 8, color: 0xFF444444});
		FlxSpriteUtil.drawCircle(spr, 65, 62, 24, FlxColor.TRANSPARENT, {thickness: 8, color: 0xFF444444});
		FlxSpriteUtil.drawCircle(spr, 104, 40, 4, 0xFF444444);
		spr.antialiasing = ClientPrefs.data.antialiasing;
		return spr;
	}

	function bumpArrow(spr:FlxSprite)
	{
		FlxTween.cancelTweensOf(spr.scale);
		spr.scale.set(1.25, 1.25);
		FlxTween.tween(spr.scale, {x: 1, y: 1}, 0.2, {ease: FlxEase.quadOut});
	}

	function changeSong(delta:Int, playSound:Bool = true)
	{
		if (player.playingMusic) return;
		var list:Array<Int> = weekSongs.get(songs[curSelected].week);
		var k:Int = list.indexOf(curSelected);
		curSelected = list[FlxMath.wrap(k + delta, 0, list.length - 1)];
		changeSelection(0, playSound);
	}

	function changeWeek(dir:Int)
	{
		if (weekOrder.length < 2 || player.playingMusic) return;
		var pos:Int = weekOrder.indexOf(songs[curSelected].week);
		var w:Int = weekOrder[FlxMath.wrap(pos + dir, 0, weekOrder.length - 1)];
		var list:Array<Int> = weekSongs.get(w);
		curSelected = weekLastSong.exists(w) ? weekLastSong.get(w) : list[0];
		changeSelection(0);
		lerpSongPos = list.indexOf(curSelected);
		listFade = 0;
		bumpArrow(dir < 0 ? weekArrowL : weekArrowR);
	}

	function toggleReorderMode()
	{
		reorderMode = !reorderMode;
		reorderText.visible = reorderMode;
		reorderHint.visible = !reorderMode;
		if (reorderMode)
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		}
		else
		{
			FlxG.save.data.freeplayWeekOrder = [for (w in weekOrder) WeekData.weeksList[w]];
			FlxG.save.flush();
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
		}
	}

	function moveWeek(dir:Int)
	{
		var w:Int = songs[curSelected].week;
		var pos:Int = weekOrder.indexOf(w);
		var np:Int = pos + dir;
		if (np < 0 || np >= weekOrder.length) return;
		weekOrder[pos] = weekOrder[np];
		weekOrder[np] = w;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
	}

	// Thumbnail: assets/shared/data/<song>/thumbnail.png (or mods/<mod>/data/<song>/thumbnail.png)
	function getThumbGraphic(song:SongMetadata):FlxGraphic
	{
		var key:String = 'data/' + Paths.formatToSongPath(song.songName) + '/thumbnail.png';
		var cacheKey:String = song.folder + '|' + key;
		if (thumbCache.exists(cacheKey)) return thumbCache.get(cacheKey);

		var path:String = Paths.getPath(key, IMAGE);
		var found:Bool = Assets.exists(path, IMAGE);
		#if MODS_ALLOWED
		if (!found) found = FileSystem.exists(path);
		#end

		var graph:FlxGraphic = found ? Paths.cacheBitmap(key, null, null, false) : null;
		thumbCache.set(cacheKey, graph);
		return graph;
	}

	function updateThumbnail()
	{
		var g:FlxGraphic = getThumbGraphic(songs[curSelected]);
		FlxTween.cancelTweensOf(thumb);
		if (g != null)
		{
			thumb.scale.set(1, 1);
			thumb.loadGraphic(g);
			var sc:Float = Math.min(thumbBoxSize / thumb.frameWidth, thumbBoxSize / thumb.frameHeight);
			thumb.scale.set(sc, sc);
			thumb.updateHitbox();
			thumb.setPosition(thumbBoxX + (thumbBoxSize - thumb.width) / 2, thumbBoxY + (thumbBoxSize - thumb.height) / 2);
			thumb.alpha = 0;
			thumb.visible = true;
			FlxTween.tween(thumb, {alpha: 1}, 0.25);
		}
		else thumb.visible = false;
		thumbPlaceholder.visible = (g == null);
	}

	override function destroy():Void
	{
		super.destroy();

		FlxG.autoPause = ClientPrefs.data.autoPause;
		if (!FlxG.sound.music.playing && !stopMusicPlay)
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
	}	
}

class SongMetadata
{
	public var songName:String = "";
	public var week:Int = 0;
	public var songCharacter:String = "";
	public var color:Int = -7179779;
	public var folder:String = "";
	public var lastDifficulty:String = null;

	public function new(song:String, week:Int, songCharacter:String, color:Int)
	{
		this.songName = song;
		this.week = week;
		this.songCharacter = songCharacter;
		this.color = color;
		this.folder = Mods.currentModDirectory;
		if(this.folder == null) this.folder = '';
	}
}
