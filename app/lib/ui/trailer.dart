import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/diag.dart';
import '../core/site.dart';
import 'player_host.dart';
import 'theme.dart';
import 'widgets.dart' show Orientation2;

/// Sound of the trailer behind a page; off until asked for.
class TrailerSound extends ValueNotifier<bool> {
  TrailerSound() : super(false);
}

/// The trailer behind a title's page: YouTube's own player, silent, with no controls. It is shown only once it
/// plays in 720p or better; until then, and where there is no such, the picture under it stays.
/// YouTube picks the quality by the size of the player, so that is laid out 1920 pixels wide or more, and scaled.
///
/// The first seconds are not shown: YouTube lays its title and its pause button over them, and over every
/// stop. So are the last ones, which it covers with other films. Its subtitles are switched off.
class Trailer extends StatefulWidget {
  const Trailer(this.ids, {super.key, required this.sound, this.onShown});

  /// At YouTube; the next is tried when one may not be shown outside it.
  final List<String> ids;
  final TrailerSound sound;
  final void Function(bool shown)? onShown;

  static bool get supported => SiteClient.hasWebView;

  /// What an app names itself to YouTube's player with: it refuses one that doesn't.
  static const origin = 'https://com.rustampy.kinolet';

  @visibleForTesting
  static String page(List<String> ids, {int most = 3840}) => '''
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body{margin:0;height:100%;overflow:hidden;background:#07080c}#p{position:fixed;left:50%;top:50%;border:0;pointer-events:none}</style>
</head><body><div id="p"></div><script>
var ids=${jsonEncode(ids)},at=0,player,told='',since=0,hd=/^(hd|highres)/,full=/^(hd1[0-9]{3}|hd2|highres)/;
function tell(s){if(told!==s.split(' ')[0]){told=s.split(' ')[0];window.flutter_inappwebview.callHandler('trailer',s);}}
function fit(){var f=document.getElementById('p'),w=Math.max(innerWidth,innerHeight*16/9)*1.12,d=window.devicePixelRatio||1,k=Math.min($most,Math.max(1920,w*d))/w/d;
f.style.width=w*k+'px';f.style.height=w*k*9/16+'px';f.style.transform='translate(-50%,-50%) scale('+1/k+')';}
function plain(){try{player.unloadModule('captions');player.unloadModule('cc');player.setOption('captions','track',{});}catch(e){}}
function sound(on){if(player&&player.mute){on?player.unMute():player.mute();}}
function next(why){at++;if(at<ids.length){since=0;tell('wait');player.loadVideoById(ids[at]);}else tell('off '+why);}
function onYouTubeIframeAPIReady(){player=new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:ids[0],
playerVars:{autoplay:1,mute:1,controls:0,disablekb:1,fs:0,playsinline:1,rel:0,iv_load_policy:3,cc_load_policy:0,origin:'$origin'},
events:{onReady:function(e){fit();e.target.mute();plain();e.target.playVideo();},onApiChange:plain,onError:function(e){next('error-'+e.data);},
onStateChange:function(e){if(e.data===0)tell('off ended');else if(e.data!==1){since=0;if(told==='on')tell('wait');}}}});fit();}
addEventListener('resize',fit);
setInterval(function(){if(!player||!player.getPlayerState||player.getPlayerState()!==1)return;
since+=.5;plain();var q=player.getPlaybackQuality(),all=player.getDuration();if(all>60&&player.getCurrentTime()>all-15)return tell('off ending');
if(since>=4&&full.test(q)||since>=9&&hd.test(q))tell('on '+q);else if(told!=='on'&&since>14)next('only-'+q);},500);
var s=document.createElement('script');s.src='https://www.youtube.com/iframe_api';s.onerror=function(){tell('off no-api');};document.head.appendChild(s);
</script></body></html>''';

  @override
  State<Trailer> createState() => _TrailerState();
}

class _TrailerState extends State<Trailer> {
  InAppWebViewController? _web;
  Timer? _wait;
  bool _ready = false, _on = false, _over = false;

  @override
  void initState() {
    super.initState();
    // The page first: it loads and the remote settles before a browser is started behind it.
    _wait = Timer(const Duration(milliseconds: 1500), () => setState(() => _ready = true));
    widget.sound.addListener(_sound);
  }

  @override
  void dispose() {
    _wait?.cancel();
    widget.sound.removeListener(_sound);
    super.dispose();
  }

  void _sound() => _web?.evaluateJavascript(source: 'sound(${widget.sound.value})');

  void _said(String what) {
    if (!mounted) return;
    Diag.log('trailer', what.split(' ').first, {'said': what});
    final on = what.startsWith('on');
    setState(() {
      _on = on;
      _over = what.startsWith('off');
    });
    widget.onShown?.call(on);
  }

@override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: PlayerHost.showing,
        builder: (context, film, _) {
          // One decoder on a TV, one thing to hear anywhere: gone while a film plays or another page is above.
          if (!_ready || _over || film || !TickerMode.valuesOf(context).enabled || ModalRoute.of(context)?.isCurrent == false) return const SizedBox();
          return ExcludeFocus(
            child: IgnorePointer(
              child: AnimatedOpacity(
                // Not 0: what is not painted at all is asleep, and never begins to play.
                opacity: _on ? 1 : .01,
                duration: K.scene,
                child: InAppWebView(
                  initialData: InAppWebViewInitialData(data: Trailer.page(widget.ids, most: Orientation2.tv ? 1920 : 3840), baseUrl: WebUri('${Trailer.origin}/'), mimeType: 'text/html', encoding: 'utf-8'),
                  initialSettings: InAppWebViewSettings(
                    mediaPlaybackRequiresUserGesture: false,
                    allowsInlineMediaPlayback: true,
                    javaScriptCanOpenWindowsAutomatically: false,
                    supportMultipleWindows: false,
                  ),
                  onConsoleMessage: (_, m) => Diag.log('trailer', 'console', {'said': m.message}),
                  onWebViewCreated: (c) {
                    _web = c;
                    Diag.log('trailer', 'created');
                    if (_on) setState(() => _on = false); // made anew after a film: dark until it plays again
                    c.addJavaScriptHandler(handlerName: 'trailer', callback: (List<dynamic> a) => _said('${a.firstOrNull}'));
                  },
                ),
              ),
            ),
          );
        },
      );
}
