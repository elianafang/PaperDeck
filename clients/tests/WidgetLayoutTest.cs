using System;
using System.Drawing;
using System.Text.Json;

static class WidgetLayoutTest {
    static void Check(bool ok,string detail){
        if(!ok)throw new Exception(detail);
    }
    static void Main(){
        var view=new WidgetLayout();
        var work=new Rectangle(-1920,0,1920,1040);
        Check(view.Desktop&&!view.Compact&&view.Opacity==75,"first launch");
        var initial=view.Fit(work,96,490,100,false);
        Check(initial.Right==-24 && initial.Size==new Size(620,490),"automatic placement");
        view.X=-1290;view.Y=89;
        view.Remember(new Size(870,720),144);
        var saved=JsonSerializer.Serialize(view);
        view=JsonSerializer.Deserialize<WidgetLayout>(saved);
        Check(view.Fit(work,96,1000,100,false)==new Rectangle(-1290,89,580,480),"logical size");
        view.Compact=true;
        var small=view.Fit(work,144,180,100,false);
        Check(small==new Rectangle(-1290,89,522,270),"mini width and anchor at 150%");
        var modal=view.Fit(work,144,180,100,true);
        Check(modal.Height>=840 && modal.Width>=750,"expand while editing");
        Check(view.Fit(work,144,180,100,false)==small,"return from modal");
        view.Compact=false;
        Check(view.Fit(work,144,1000,100,false).Size==new Size(870,720),"manual frame retained");
        view.Automatic();
        Check(view.Fit(work,96,8000,100,false).Height==850,"limit to list viewport");
        view.Width=int.MaxValue;view.Opacity=9;view.Y=null;
        view.Validate();
        Check(!view.X.HasValue && view.Opacity==75 && view.Width==0,"bad user settings");
        int checks=0;
        foreach(var screen in new[]{work,new Rectangle(0,0,1280,680),new Rectangle(0,-864,1536,824)})
        foreach(int dpi in new[]{96,120,144,192,384})
        foreach(int percent in new[]{80,100,125,150})
        foreach(bool mini in new[]{true,false})
        foreach(bool needsRoom in new[]{true,false})
        foreach(int x in new[]{-4000,800,3999}){
            view.X=x;view.Y=x;view.Compact=mini;
            var bounds=view.Fit(screen,dpi,800,percent,needsRoom);
            Check(screen.Contains(bounds)&&bounds.Width>0&&bounds.Height>0,"inside current work area");
            checks++;
        }
        Console.WriteLine("PASS window geometry, persistence, auto size, modal restoration and "+checks+" screen / scale cases");
    }
}
