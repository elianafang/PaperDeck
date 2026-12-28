using System;
using System.Drawing;

// Persist only presentation options. Width and height are in 96-DPI units;
// the two modes share the current top-left anchor in desktop coordinates.
sealed class WidgetLayout {
    public bool Desktop {get;set;} = true;
    public bool Compact {get;set;}
    public int Opacity {get;set;} = 75;
    public int? X {get;set;}
    public int? Y {get;set;}
    public int Width {get;set;}
    public int Height {get;set;}

    public static int Clamp(int n,int low,int high) => Math.Max(low,Math.Min(high,n));
    public static int Pixels(int dip,int dpi) => (int)Math.Round(dip*Clamp(dpi,72,768)/96d);
    public void Validate(){
        if(Opacity!=60 && Opacity!=75 && Opacity!=90 && Opacity!=100)Opacity=75;
        if(Width<380 || Height<200 || Width>16384 || Height>16384)Automatic();
        if(!X.HasValue || !Y.HasValue)X=Y=null;
    }
    public void Automatic(){ Width=Height=0; }
    public void Remember(Size size,int dpi){
        Width=Clamp((int)Math.Round(size.Width*96d/dpi),380,16384);
        Height=Clamp((int)Math.Round(size.Height*96d/dpi),200,16384);
    }
    public Rectangle Fit(Rectangle work,int dpi,int contentHeight,int fontPercent,bool dialog){
        bool mini=Compact&&!dialog;
        int font=Clamp(fontPercent,80,150);
        int w=mini ? 348*Math.Max(100,font)/100 : (Width>0?Width:620);
        int h=mini ? Clamp(contentHeight,90,640) :
            (Height>0?Height:Clamp(contentHeight,224,850));
        if(dialog){ w=Math.Max(w,500); h=Math.Max(h,560); }
        int width=Math.Min(work.Width,Pixels(w,dpi));
        int height=Math.Min(work.Height,Pixels(h,dpi));
        int x=Clamp(X??(work.Right-width-Pixels(24,dpi)),work.Left,work.Right-width);
        int y=Clamp(Y??(work.Top+Pixels(28,dpi)),work.Top,work.Bottom-height);
        return new Rectangle(x,y,width,height);
    }
}
