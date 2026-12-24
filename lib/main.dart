import 'dart:convert';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

const channel = MethodChannel('nexus/attendance');
const gpsError = 'Location not available, turn on GPS and try again';
void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const NexusApp()); }
class NexusApp extends StatelessWidget {
  const NexusApp({super.key});
  @override Widget build(BuildContext context) => MaterialApp(
    title: 'GPS Map Camera', debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true).copyWith(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green, brightness: Brightness.dark)),
    home: const Home());
}
class Record {
  final String id, raw, stamped, place;
  final double lat, lon;
  final DateTime captured, displayed;
  final bool edited;
  String? uri;
  Record({required this.id, required this.raw, required this.stamped, required this.place, required this.lat, required this.lon, required this.captured, required this.displayed, this.edited=false, this.uri});
  Map<String,dynamic> json() => {'id':id,'raw':raw,'stamped':stamped,'place':place,'lat':lat,'lon':lon,'captured':captured.toIso8601String(),'displayed':displayed.toIso8601String(),'edited':edited,'uri':uri};
  factory Record.from(Map<String,dynamic> j) => Record(id:j['id'],raw:j['raw'],stamped:j['stamped'],place:j['place'],lat:(j['lat'] as num).toDouble(),lon:(j['lon'] as num).toDouble(),captured:DateTime.parse(j['captured']),displayed:DateTime.parse(j['displayed']),edited:j['edited']??false,uri:j['uri']);
}
class Store {
  static Future<Directory> dir() async { final d=Directory(p.join((await getApplicationDocumentsDirectory()).path,'attendance')); await d.create(recursive:true); return d; }
  static Future<File> index() async => File(p.join((await dir()).path,'history.json'));
  static Future<List<Record>> load() async {
    final f=await index(); if (!await f.exists()) return [];
    final a=jsonDecode(await f.readAsString()) as List;
    return a.map((e)=>Record.from(Map<String,dynamic>.from(e))).toList()..sort((a,b)=>b.captured.compareTo(a.captured));
  }
  static Future<void> save(List<Record> records) async {
    final f=await index(); final tmp=File('${f.path}.tmp'); await tmp.writeAsString(jsonEncode(records.map((e)=>e.json()).toList()),flush:true); await tmp.rename(f.path);
  }
  static Future<String> path(String name) async => p.join((await dir()).path,name);
}
Future<Position> location() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) throw Exception();
    var permission=await Geolocator.checkPermission();
    if (permission==LocationPermission.denied) permission=await Geolocator.requestPermission();
    if (permission==LocationPermission.denied || permission==LocationPermission.deniedForever) throw Exception();
    final pos=await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(accuracy:LocationAccuracy.high,timeLimit:Duration(seconds:25)));
    if (pos.isMocked) throw Exception();
    return pos;
  } catch (_) { throw Exception(gpsError); }
}
Future<String> placeName(Position pos) async {
  try {
    final list=await placemarkFromCoordinates(pos.latitude,pos.longitude).timeout(const Duration(seconds:8));
    if (list.isEmpty) return 'Location name unavailable';
    final a=list.first; final parts=<String>[];
    for(final s in [a.street,a.subLocality,a.locality,a.subAdministrativeArea,a.administrativeArea,a.postalCode,a.country]) { if(s!=null && s.isNotEmpty && !parts.contains(s)) parts.add(s); }
    return parts.isEmpty?'Location name unavailable':parts.join(', ');
  } catch (_) { return 'Location name unavailable'; }
}
// Render at a fixed reference width, then scale to the photograph.
Future<void> stamp(Record r) async {
  final decoded=img.decodeImage(await File(r.raw).readAsBytes());
  if(decoded==null) throw Exception('Cannot decode photo');
  var photo=img.bakeOrientation(decoded);
  if(photo.width>2000) photo=img.copyResize(photo,width:2000);
  const w=1000; final font=img.arial48; const line=60;
  String clean(String s)=>s.replaceAll(RegExp(r'[^\x20-\x7E]'),'?');
  List<String> wrap(String s) {
    final words=clean(s).split(' '); final out=<String>[]; var row='';
    for(final word in words) { if(row.isNotEmpty && '$row $word'.length>32) {out.add(row);row='';} row=row.isEmpty?word:'$row $word'; }
    if(row.isNotEmpty) out.add(row); return out;
  }
  final lines=<String>[
    DateFormat('hh:mm a','en_US').format(r.displayed),
    DateFormat('EEEE, dd/MM/yyyy','en_US').format(r.displayed),
    ...wrap(r.place),
    'Lat ${r.lat.toStringAsFixed(6)}  Long ${r.lon.toStringAsFixed(6)}',
  ];
  final h=76+lines.length*line+20;
  final panel=img.Image(width:w,height:h,numChannels:4);
  img.fill(panel,color:img.ColorRgba8(0,0,0,190));
  img.fillRect(panel,x1:0,y1:0,x2:w-1,y2:75,color:img.ColorRgba8(0,130,65,255));
  final white=img.ColorRgba8(255,255,255,255);
  img.drawString(panel,'GPS Map Camera',font:font,x:20,y:12,color:white);
  for(var i=0;i<lines.length;i++) { img.drawString(panel,lines[i],font:font,x:20,y:80+i*line,color:white); }
  final width=(photo.width*0.88).round(); final scaled=img.copyResize(panel,width:width);
  img.compositeImage(photo,scaled,dstX:12,dstY:photo.height-scaled.height-12);
  await File(r.stamped).writeAsBytes(img.encodeJpg(photo,quality:94),flush:true);
  await FileImage(File(r.stamped)).evict();
}
Future<void> publish(Record r) async {
  r.uri=await channel.invokeMethod<String>('gallery',{'path':r.stamped,'id':r.id,'uri':r.uri});
}
Future<void> share(Record r,bool whatsapp) async {
  await channel.invokeMethod('share',{'path':r.stamped,'whatsapp':whatsapp});
}
void message(BuildContext context,Object e) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ','')))); }
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState()=>_HomeState(); }
class _HomeState extends State<Home> {
  List<Record> records=[]; bool busy=false; String? error;
  @override void initState(){super.initState(); reload();}
  Future<void> reload() async {try {final r=await Store.load(); if(mounted)setState((){records=r;error=null;});}catch(e){if(mounted)setState(()=>error='History could not be loaded: $e');}}
  Future<void> capture() async {
    if(busy)return; setState(()=>busy=true);
    try {
      final cameras=await availableCameras();
      final front=cameras.where((c)=>c.lensDirection==CameraLensDirection.front).firstOrNull;
      if(front==null) throw Exception('Front camera not available');
      if(!mounted)return;
      await Navigator.push(context,MaterialPageRoute(builder:(_)=>Capture(camera:front)));
      await reload();
    }catch(e){if(mounted)message(context,e);}finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('GPS Map Camera')),body:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Spacer(), const Icon(Icons.camera_alt_outlined,size:76),const SizedBox(height:24),
    FilledButton.icon(onPressed:busy?null:capture,icon:const Icon(Icons.camera_alt),label:const Padding(padding:EdgeInsets.all(18),child:Text('Take Attendance Photo',style:TextStyle(fontSize:19)))),
    const SizedBox(height:14),OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>History(records:records,onChanged:reload))),icon:const Icon(Icons.history),label:Text('History (${records.length})')),
    if(error!=null) Text(error!,style:const TextStyle(color:Colors.redAccent)),const Spacer(),
  ])));
}
class Capture extends StatefulWidget { final CameraDescription camera; const Capture({super.key,required this.camera}); @override State<Capture> createState()=>_CaptureState(); }
class _CaptureState extends State<Capture> {
  CameraController? controller; bool busy=false; String? error;
  @override void initState(){super.initState(); init();}
  Future<void> init() async {
    final c=CameraController(widget.camera,ResolutionPreset.high,enableAudio:false);
    controller=c;
    try {await c.initialize(); if(mounted)setState((){});} catch(e){if(mounted)setState(()=>error='Camera permission denied or camera unavailable. Allow camera access in Settings.');}
  }
  @override void dispose(){controller?.dispose();super.dispose();}
  Future<void> take() async {
    if(busy)return; setState(()=>busy=true);
    try {
      final pos=await location();
      final shot=await controller!.takePicture(); final time=DateTime.now();
      final place=await placeName(pos); final id=time.microsecondsSinceEpoch.toString();
      final raw=await Store.path('$id-raw.jpg'); final out=await Store.path('$id.jpg');
      await File(shot.path).copy(raw);
      final r=Record(id:id,raw:raw,stamped:out,place:place,lat:pos.latitude,lon:pos.longitude,captured:time,displayed:time);
      await stamp(r);
      if(!mounted)return;
      await Navigator.push(context,MaterialPageRoute(builder:(_)=>Preview(record:r)));
      if(mounted) Navigator.pop(context);
    }catch(e){if(mounted)message(context,e.toString().contains(gpsError)?gpsError:e);}finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Attendance camera')),body:error!=null?Center(child:Text(error!)):controller?.value.isInitialized!=true?const Center(child:CircularProgressIndicator()):Column(children:[Expanded(child:Center(child:CameraPreview(controller!))),SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:FilledButton.icon(onPressed:busy?null:take,icon:const Icon(Icons.camera),label:Text(busy?'Getting location…':'Capture'))))]));
}
class Preview extends StatefulWidget {
  final Record record; final bool existing; final VoidCallback? onChanged;
  const Preview({super.key,required this.record,this.existing=false,this.onChanged});
  @override State<Preview> createState()=>_PreviewState();
}
class _PreviewState extends State<Preview> {
  bool saved=false,busy=false; late Record r;
  @override void initState(){super.initState();r=widget.record;saved=widget.existing;}
  Future<void> save() async {
    setState(()=>busy=true);
    try {
      final all=await Store.load(); all.removeWhere((e)=>e.id==r.id); all.add(r);
      await Store.save(all); saved=true;
      try {await publish(r); await Store.save(all);} catch(e) {if(mounted)message(context,'Saved in app; gallery export failed. Try again. $e');}
      widget.onChanged?.call(); if(mounted){setState((){});message(context,'Attendance saved');}
    }catch(e){if(mounted)message(context,e);}finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> doShare(bool wa) async {try {await share(r,wa);}catch(e){if(mounted)message(context,e);}}
  Future<void> edit() async {
    final date=await showDatePicker(context:context,initialDate:r.displayed,firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(date==null || !mounted)return;
    final t=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(r.displayed));
    if(t==null || !mounted)return;
    final locationController=TextEditingController(text:r.place);
    final locationChanged=await showDialog<bool>(context:context,builder:(dialogContext)=>AlertDialog(
      title:const Text('Edit location'),
      content:TextField(controller:locationController,autofocus:true,maxLines:2,decoration:const InputDecoration(labelText:'Area / place name',hintText:'e.g. Muthiahpuram, Thoothukudi')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save')),
      ],
    ));
    if(locationChanged!=true || !mounted){locationController.dispose();return;}
    final editedPlace=locationController.text.trim();
    locationController.dispose();
    if(editedPlace.isEmpty){message(context,'Location cannot be empty');return;}
    final next=Record(id:r.id,raw:r.raw,stamped:r.stamped,place:editedPlace,lat:r.lat,lon:r.lon,captured:r.captured,displayed:DateTime(date.year,date.month,date.day,t.hour,t.minute),edited:true,uri:r.uri);
    setState(()=>busy=true);
    try {await stamp(next); r=next; await save();}catch(e){if(mounted)message(context,e);}finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.existing?'Attendance photo':'Photo preview')),body:Column(children:[Expanded(child:Center(child:InteractiveViewer(child:Image.file(File(r.stamped),key:ValueKey('${r.id}-${r.displayed}'),fit:BoxFit.contain)))),SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
    if(!saved) SizedBox(width:double.infinity,child:FilledButton(onPressed:busy?null:save,child:const Text('Save attendance'))),
    Row(children:[Expanded(child:FilledButton(onPressed:busy?null:()=>doShare(true),child:const Text('Share to WhatsApp'))),const SizedBox(width:8),Expanded(child:OutlinedButton(onPressed:busy?null:()=>doShare(false),child:const Text('Share')))]),
    if(saved) TextButton.icon(onPressed:busy?null:edit,icon:const Icon(Icons.edit),label:const Text('Edit date, time & location')),
    if(saved && r.uri==null) TextButton(onPressed:busy?null:save,child:const Text('Retry gallery export')),
  ])))]));
}
class History extends StatefulWidget { final List<Record> records; final Future<void> Function() onChanged; const History({super.key,required this.records,required this.onChanged}); @override State<History> createState()=>_HistoryState(); }
class _HistoryState extends State<History> {
  late List<Record> records=widget.records;
  Future<void> refresh() async {final a=await Store.load();if(mounted)setState(()=>records=a);await widget.onChanged();}
  @override Widget build(BuildContext context) {
    final groups=<String,List<Record>>{};
    for(final r in records){final k=DateFormat('yyyy-MM-dd').format(r.displayed);(groups[k]??=[]).add(r);}
    final keys=groups.keys.toList()..sort((a,b)=>b.compareTo(a));
    return Scaffold(appBar:AppBar(title:const Text('Attendance history')),body:records.isEmpty?const Center(child:Text('No attendance photos yet')):ListView(children:[for(final k in keys)...[
      Padding(padding:const EdgeInsets.all(12),child:Text(DateFormat('EEEE, dd MMM yyyy','en_US').format(DateTime.parse(k)),style:Theme.of(context).textTheme.titleMedium)),
      GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:3,crossAxisSpacing:5,mainAxisSpacing:5),itemCount:groups[k]!.length,itemBuilder:(context,i){final r=groups[k]![i];return InkWell(onTap:() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>Preview(record:r,existing:true,onChanged:refresh)));await refresh();},child:Image.file(File(r.stamped),fit:BoxFit.cover,cacheWidth:300,errorBuilder:(_,__,___)=>const Icon(Icons.broken_image)));}),
    ]]));
  }
}
