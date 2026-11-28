using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;

namespace BlueStar
{
    sealed partial class PetWindow
    {
        sealed class ReferenceBinding
        {
            public int Id;
            public FileStar Star;
            public PinnedViewer Viewer;
            public ReferenceTether Tether;
            public Point Anchor;
            public double AttachedAt;
        }
        const int MaxReferences=3;
        readonly List<ReferenceBinding> references=new List<ReferenceBinding>(MaxReferences);
        readonly SemaphoreSlim referenceOpenQueue=new SemaphoreSlim(1);
        int nextReferenceId;
        bool referencePreview;
        bool referenceButtonDown,polledReferenceDrag;
        Point? referencePressOrigin;
        bool catchButtonDown;
        PinnedViewer windowCandidate;
        Rect candidateFrame;
        bool candidateDragged,candidateEligible;
        const double WindowContactHold=1.5;
        double contactSince=-1;
        Point contactOrigin,contactToe;
        Vector contactInward;
        bool HasReference { get { return references.Count>0; } }
        bool CanAddReference { get { return references.Count<MaxReferences && !exiting; } }
        bool HasReferenceTether { get { return references.Exists(binding=>binding.Tether!=null); } }
        internal static bool ReferenceButtonDown() { return DragButtonDown(); }

        [DllImport("user32.dll")]
        static extern IntPtr WindowFromPhysicalPoint(System.Drawing.Point p);

        void SampleReferencePress(Point pixel)
        {
            // Foreground media apps can delay delivery of the activation click to WPF.
            // Start the existing drag from its true origin when the button is already moving.
            bool down=DragButtonDown();
            if(down && !referenceButtonDown)
            {
                polledReferenceDrag=false;
                var screen=new System.Drawing.Point((int)pixel.X,(int)pixel.Y);
                var local=PointFromScreen(pixel);
                if(!pressed && !handlingDrop && !binCommand && orbits.Grabbed==null && exportingStar==null &&
                    WindowFromPhysicalPoint(screen)==new WindowInteropHelper(this).Handle && orbits.Hit(local)==null &&
                    (Art.InsideHeart(local) || Art.LegAt(local)>=0)) referencePressOrigin=pixel;
            }
            referenceButtonDown=down;
            if(!down || pressed) { referencePressOrigin=null; return; }
            if(!referencePressOrigin.HasValue) return;
            var travel=PresentationSource.FromVisual(this).CompositionTarget.TransformFromDevice.Transform(pixel-referencePressOrigin.Value);
            if(travel.LengthSquared<25) return;
            BeginPetPress(referencePressOrigin.Value,true);
            referencePressOrigin=null; polledReferenceDrag=true;
        }

        bool ReferenceTarget(string[] paths,Point point,out Point anchor)
        {
            anchor=point;
            return CanAddReference && !binCommand && !handlingDrop &&
                paths.Length==1 && PinnedViewer.IsSupportedFile(paths[0]) && Art.TryGripPoint(point,out anchor);
        }
        void ClearReferencePreview()
        {
            if(!referencePreview) return;
            referencePreview=false;
            Art.ClearGrip();
            orbits.ShowGripHint(null);
            orbits.ShowGripStar(null,new Point(),0);
        }
        void PreviewReference(Point anchor,Point pointer)
        {
            referencePreview=true;
            Vector direction=anchor-Art.Heart;
            if(direction.LengthSquared>0) direction.Normalize();
            Art.SetGrip(anchor,direction,0,true);
            orbits.ShowGripHint(pointer);
            if(exportingWholeStar) orbits.ShowGripStar(exportingStar,pointer,1);
        }
        ReferenceBinding ReserveReference(FileStar star,Point anchor)
        {
            if(!CanAddReference) return null;
            var binding=new ReferenceBinding { Id=++nextReferenceId,Star=star,Anchor=anchor };
            references.Add(binding);
            Art.Idle.Stop(); ResetRoam(); Art.Swim.Strength=0;
            return binding;
        }
        async void OpenReference(FileStar star,Point anchor)
        {
            if(!CanAddReference) return;
            if(!File.Exists(star.Paths[0]))
            {
                ClearReferencePreview(); EndFileHover(); Say("原位置未找到这个文件",3); return;
            }
            var binding=ReserveReference(star,anchor);
            Vector direction=anchor-Art.Heart;
            Art.SetGrip(anchor,direction,0,true);
            Art.PromoteGrip(binding.Id);
            Art.SetGrip(anchor,direction,0,false,null,binding.Id);
            ClearReferencePreview(); EndFileHover(); CloseStarFiles();
            orbits.Remove(star);
            orbits.ShowGripStar(star,anchor,1,binding.Id);
            string path=star.Paths[0];
            await referenceOpenQueue.WaitAsync();
            try
            {
                // Give the catching feet a beat before the shell brings the viewer forward.
                await Task.Delay(190);
                if(!references.Contains(binding)) return;
                IntPtr[] attachedHandles=references.Where(item=>item.Viewer!=null).Select(item=>item.Viewer.Handle).ToArray();
                var viewer=await PinnedViewer.OpenAsync(path,attachedHandles);
                if(!references.Contains(binding)) { if(viewer!=null) viewer.Dispose(); return; }
                if(viewer==null)
                {
                    EndReference(binding); Say("未找到可夹持的独立窗口，小星已回轨",3); return;
                }
                if(!TryAttachReference(binding,viewer,anchor,null))
                {
                    EndReference(binding); Say("这个窗口已被夹持，小星已回轨",3);
                }
            }
            catch(Exception ex)
            {
                if(!references.Contains(binding)) return;
                EndReference(binding);
                Say("参照打开失败，小星已回轨 · "+ex.Message,4);
            }
            finally { referenceOpenQueue.Release(); }
        }
        bool OwnsWindow(IntPtr handle)
        {
            return references.Exists(binding=>binding.Viewer!=null && binding.Viewer.Handle==handle);
        }
        bool TryAttachReference(ReferenceBinding binding,PinnedViewer viewer,Point anchor,Vector? edge)
        {
            if(binding==null || !references.Contains(binding) || binding.Viewer!=null || OwnsWindow(viewer.Handle))
            {
                if(!references.Exists(item=>item.Viewer==viewer)) viewer.Dispose();
                return false;
            }
            bool first=!HasReferenceTether;
            binding.Viewer=viewer;
            if(!viewer.PinTopmost()) throw new InvalidOperationException("窗口未能置顶");
            Topmost=true;
            binding.Tether=new ReferenceTether(this,viewer,anchor,edge,first);
            if(first)
            {
                referenceButtonDown=DragButtonDown(); polledReferenceDrag=false; referencePressOrigin=null;
            }
            binding.Anchor=binding.Tether.Anchor;
            binding.AttachedAt=elapsed.Elapsed.TotalSeconds;
            Art.SetGrip(binding.Anchor,binding.Tether.Outward,binding.Tether.Load,false,binding.Tether.EdgeSpan,binding.Id);
            return true;
        }
        void StopWatchingWindow()
        {
            ResetContact();
            candidateDragged=candidateEligible=false;
            if(windowCandidate==null) return;
            windowCandidate.Dispose(); windowCandidate=null;
        }
        void ResetContact()
        {
            contactSince=-1; Art.ContactProgress=-1;
        }
        void CatchDraggedWindow(double now)
        {
            bool down=DragButtonDown(), started=down && !catchButtonDown;
            catchButtonDown=down;
            if(!down || !CanAddReference || pressed || coasting || draggingFiles || handlingDrop || binCommand ||
                orbits.Grabbed!=null || exportingStar!=null || panel!=null || starFiles!=null)
            { StopWatchingWindow(); return; }
            if(started)
            {
                windowCandidate=PinnedViewer.WindowAtPress(new WindowInteropHelper(this).Handle);
                if(windowCandidate!=null && OwnsWindow(windowCandidate.Handle)) StopWatchingWindow();
                if(windowCandidate!=null) candidateFrame=windowCandidate.Bounds;
            }
            if(windowCandidate==null) return;
            if(OwnsWindow(windowCandidate.Handle)) { StopWatchingWindow(); return; }
            Rect frame=windowCandidate.NormalBounds,previous=candidateFrame; candidateFrame=frame;
            var gesture=windowCandidate.ReadGesture(frame);
            bool movingFrame=gesture==PinnedViewer.Gesture.Moving;
            if(frame.IsEmpty || previous.IsEmpty || frame.Size!=previous.Size || gesture==PinnedViewer.Gesture.Sizing)
            { StopWatchingWindow(); return; }
            if(movingFrame && frame.Location!=previous.Location) candidateDragged=true;
            if(!candidateDragged) return;
            // Custom player chrome can stop reporting a move while its caption is held still.
            if(!movingFrame && (frame.Location!=previous.Location || !windowCandidate.Foreground))
            { StopWatchingWindow(); return; }
            Rect body=ReferenceTether.PhysicalPetFrame(new WindowInteropHelper(this).Handle);
            if(body.IsEmpty || body.Width<=0 || ActualWidth<=0) { ResetContact(); return; }
            double scale=ActualWidth/body.Width;
            var local=new Rect((frame.X-body.X)*scale,(frame.Y-body.Y)*scale,frame.Width*scale,frame.Height*scale);
            Point touch; Vector inward;
            Vector drift=local.Location-contactOrigin;
            if(contactSince>=0 && drift.LengthSquared<=36)
            {
                // A stationary hand keeps its contact while the unpinned legs breathe.
                touch=contactToe+drift; inward=contactInward;
            }
            else if(!Art.TryWindowContact(local,out touch,out inward,contactSince>=0)) { ResetContact(); return; }
            else
            {
                if(contactSince>=0 && (touch-contactToe).Length>ActualWidth*0.20) ResetContact();
                contactOrigin=local.Location; contactToe=touch; contactInward=inward;
            }
            if(!candidateEligible)
            {
                if(!windowCandidate.CanCatchOpenWindow()) { StopWatchingWindow(); return; }
                candidateEligible=true;
            }
            if(contactSince<0 || Art.ContactNormal!=inward) Art.ContactPoint=touch;
            else
            {
                Vector delta=touch-Art.ContactPoint;
                Vector normalStep=inward*Vector.Multiply(delta,inward);
                Art.ContactPoint+=normalStep+(delta-normalStep)*(1-Math.Exp(-18*Math.Max(0,now-Art.Time)));
            }
            if(contactSince<0) contactSince=now;
            Art.ContactNormal=inward;
            Art.ContactSpan=ReferenceTether.SpanAlongEdge(local,Art.ContactPoint,inward,5,ActualWidth/300);
            Art.ContactProgress=Math.Min(1,(now-contactSince)/WindowContactHold);
            if(Art.ContactProgress<1) return;
            var viewer=windowCandidate; windowCandidate=null;
            ResetContact();
            var binding=ReserveReference(null,touch);
            try
            {
                if(!TryAttachReference(binding,viewer,touch,inward)) { EndReference(binding); return; }
                Art.ContactPoint=binding.Anchor;
                Art.ContactSpan=binding.Tether.EdgeSpan;
                Art.ContactFlashAt=now;
            }
            catch(InvalidOperationException) { EndReference(binding); }
        }
        void EndAllReferences()
        {
            StopWatchingWindow();
            ClearReferencePreview();
            while(references.Count>0) EndReference(references[references.Count-1]);
        }
        void EndSelectedReference(Point point)
        {
            var binding=references.OrderBy(item=>(item.Anchor-point).LengthSquared).FirstOrDefault();
            EndReference(binding);
        }
        void EndReference(ReferenceBinding binding,bool returnToOrbit=true)
        {
            if(binding==null || !references.Remove(binding)) return;
            if(binding.Tether!=null) binding.Tether.Dispose();
            if(binding.Viewer!=null) binding.Viewer.Dispose();
            orbits.ShowGripStar(null,binding.Anchor,0,binding.Id);
            if(returnToOrbit && binding.Star!=null) orbits.ReturnFromGrip(binding.Star,binding.Anchor);
            Art.ClearGrip(binding.Id);
            if(!HasReference) Art.ContactFlashAt=double.NegativeInfinity;
            Topmost=Settings.Pinned || HasReferenceTether;
        }
        bool AdvanceReferenceBinding(ReferenceBinding binding,double now,double dt,bool passive)
        {
            var tether=binding.Tether;
            bool torn;
            if(!tether.Advance(dt,moving || coasting,passive,out torn))
            {
                EndReference(binding,!torn); return false;
            }
            binding.Anchor=tether.Anchor;
            Art.SetGrip(binding.Anchor,tether.Outward,tether.Load,false,tether.EdgeSpan,binding.Id);
            double remaining=1-(now-binding.AttachedAt)/0.30;
            orbits.ShowGripStar(remaining>0?binding.Star:null,binding.Anchor,Math.Max(0,remaining),binding.Id);
            return true;
        }
        void AdvanceReference(double now,double dt)
        {
            CatchDraggedWindow(now);
            // Only the window receiving input can move the shared pet. Read each
            // gesture before moving any window so passive followers cannot elect themselves.
            ReferenceBinding driver=null;
            int attached=0, driverPriority=0;
            foreach(var binding in references)
            {
                if(binding.Tether==null) continue;
                attached++;
                int priority=binding.Tether.SampleGesture();
                if(priority>driverPriority) { driver=binding; driverPriority=priority; }
            }
            if(driver!=null)
            {
                StopReferenceCoast();
                AdvanceReferenceBinding(driver,now,dt,false);
            }
            for(int i=0;i<references.Count;)
            {
                var binding=references[i];
                if(binding==driver || binding.Tether==null || AdvanceReferenceBinding(binding,now,dt,attached>1)) i++;
            }
        }
        void StopReferenceCoast()
        {
            if(coasting) { coasting=false; velocity=new Vector(); }
        }
        internal void ReleaseReferenceVelocity(Vector dipVelocity)
        {
            if(pressed || moving) return;
            double speed=dipVelocity.Length;
            if(speed<2) return;
            velocity=dipVelocity*Math.Min(1,Width*2.8/speed);
            Art.Wake.Follow(velocity,1.0/60); Art.Wake.Release();
            coasting=true;
        }
        public void SetPinned(bool value)
        {
            Settings.Pinned=value; Topmost=value || HasReferenceTether; Persist();
        }
    }
}
