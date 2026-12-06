using System;
using System.Collections.Generic;
using System.IO;

namespace BlueStar
{
    enum PetCue { Charge, Resonance, Chime, Attract, Absorb, Ambient, Appear, Disappear, Roam, RoamUndertow, RoamEcho, RoamVeil, Blink, Constellation, GrandCall, GrandStrike, GrandChoir }

    sealed class PetAudio : IDisposable
    {
        readonly Dictionary<PetCue,PcmPlayback> players=new Dictionary<PetCue,PcmPlayback>();
        readonly HashSet<PetCue> invalidResources=new HashSet<PetCue>();
        readonly PcmPlayback.Output output=new PcmPlayback.Output();
        readonly PetCue[] roamCues={PetCue.Roam,PetCue.RoamUndertow,PetCue.RoamEcho,PetCue.RoamVeil};
        int roamCuesLeft;
        PcmPlayback foreground, motion, chargeRise;
        bool enabled, hovering, hoverPlaying, fadingMotion;
        double gain, hoverEnvelope, motionEnvelope=1, motionFadeSeconds;
        double hoverCheckDelay;
        string lastError;

        public PetAudio(bool sound,int percent)
        {
            roamCuesLeft=roamCues.Length;
            SetVolume(percent);
            SetEnabled(sound);
        }

        PcmPlayback Load(PetCue cue)
        {
            if(invalidResources.Contains(cue)) return null;
            string name=cue.ToString().ToLowerInvariant()+".wav";
            try
            {
                using(var stream=typeof(PetAudio).Assembly.GetManifestResourceStream(name))
                {
                    if(stream==null) throw new InvalidDataException("Missing embedded WAV.");
                    using(var reader=new BinaryReader(stream))
                        return new PcmPlayback(reader.ReadBytes((int)stream.Length),output);
                }
            }
            catch(InvalidDataException e) { Report(cue,name+" "+e.Message); }
            catch(IOException e) { Report(cue,name+" "+e.Message); }
            invalidResources.Add(cue);
            return null;
        }

        PcmPlayback Player(PetCue cue)
        {
            PcmPlayback player;
            if(!players.TryGetValue(cue,out player))
            {
                player=Load(cue);
                if(player!=null) players.Add(cue,player);
            }
            return player;
        }

        bool Start(PetCue cue,PcmPlayback player)
        {
            if(player==null) return false;
            player.Volume=gain;
            bool started=player.Play();
            if(player.LastError!=null) Report(cue,player.LastError);
            return started;
        }

        void Report(PetCue cue,string error)
        {
            if(error!=lastError)
            {
                lastError=error;
                try
                {
                    string folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"BlueStarPet");
                    Directory.CreateDirectory(folder);
                    File.WriteAllText(Path.Combine(folder,"audio-error.txt"),DateTime.UtcNow.ToString("u")+" "+cue+" "+error+Environment.NewLine);
                }
                catch(IOException) { }
                catch(UnauthorizedAccessException) { }
            }
        }

        public void SetVolume(int percent)
        {
            gain=percent/100.0;
            foreach(var pair in players)
                pair.Value.Volume=gain*(pair.Key==PetCue.Attract?hoverEnvelope:pair.Value==motion?motionEnvelope:1);
            if(chargeRise!=null) chargeRise.Volume=gain;
        }

        public void SetEnabled(bool sound)
        {
            enabled=sound;
            if(sound) return;
            foreach(var player in players.Values) player.Stop();
            if(chargeRise!=null) chargeRise.Stop();
            foreground=motion=null;
            fadingMotion=hovering=hoverPlaying=false;
            hoverEnvelope=hoverCheckDelay=0;
        }

        public void Play(PetCue cue)
        {
            if(!enabled) return;
            FadeMotion();
            if(foreground!=null) foreground.Stop();
            foreground=Player(cue);
            Start(cue,foreground);
        }

        public void PlayLayer(PetCue cue)
        {
            if(enabled) Start(cue,Player(cue));
        }

        public void PlayChargeRise()
        {
            if(!enabled) return;
            if(chargeRise==null) chargeRise=Load(PetCue.Constellation);
            Start(PetCue.Constellation,chargeRise);
        }

        public void PlayRoam(Random random)
        {
            if(!enabled) return;
            int first=0;
            if(roamCuesLeft==0)
            {
                // The last sound drawn from the previous round sits at index zero.
                roamCuesLeft=roamCues.Length;
                first=1;
            }
            int index=random.Next(first,roamCuesLeft);
            PetCue cue=roamCues[index];
            roamCuesLeft--;
            roamCues[index]=roamCues[roamCuesLeft];
            roamCues[roamCuesLeft]=cue;
            PlayMotion(cue,0.38);
        }

        public void PlayMotion(PetCue cue,double fadeSeconds=0.12)
        {
            if(!enabled) return;
            if(motion!=null) motion.Stop();
            motion=Player(cue); fadingMotion=false; motionEnvelope=1; motionFadeSeconds=fadeSeconds;
            Start(cue,motion);
        }

        public void FadeMotion() { fadingMotion=motion!=null; }

        public void StartHover()
        {
            if(!enabled) return;
            FadeMotion();
            var hover=Player(PetCue.Attract);
            hovering=true;
            if(hover==null || (!hoverPlaying && hoverCheckDelay>0) || (hoverPlaying && hover.IsPlaying)) return;
            hoverEnvelope=1;
            hoverPlaying=Start(PetCue.Attract,hover);
            hoverCheckDelay=1;
        }

        public void EndHover()
        {
            hovering=false;
            if(!hoverPlaying) hoverCheckDelay=0;
        }

        public void Advance(double dt)
        {
            if(hovering && hoverCheckDelay>0)
            {
                hoverCheckDelay=Math.Max(0,hoverCheckDelay-dt);
                if(hoverCheckDelay==0)
                {
                    var attract=players[PetCue.Attract];
                    if(!hoverPlaying || attract.NeedsRouteRecovery)
                    {
                        hoverPlaying=false;
                        StartHover();
                    }
                    else if(attract.IsPlaying) hoverCheckDelay=1;
                }
            }
            if(fadingMotion)
            {
                motionEnvelope=Math.Max(0,motionEnvelope-dt/motionFadeSeconds);
                motion.Volume=gain*motionEnvelope;
                if(motionEnvelope==0) { motion.Stop(); motion=null; fadingMotion=false; }
            }
            if(!hoverPlaying || (hovering && hoverEnvelope>=1)) return;
            hoverEnvelope=Math.Max(0,Math.Min(1,hoverEnvelope+(hovering?dt/0.035:-dt/0.45)));
            var hover=players[PetCue.Attract];
            hover.Volume=gain*hoverEnvelope;
            if(hoverEnvelope==0) { hover.Stop(); hoverPlaying=false; }
        }

        public void Dispose()
        {
            enabled=false;
            foreach(var player in players.Values) player.Dispose();
            if(chargeRise!=null) chargeRise.Dispose();
            output.Dispose();
        }
    }
}
