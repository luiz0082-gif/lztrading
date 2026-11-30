//+------------------------------------------------------------------+
//|                                                        Panel.mqh  |
//|  Painel leve, atualizado em OnTimer, nunca no caminho critico.   |
//|  02 §9. Minimizar/restaurar via botao.                           |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_PANEL_MQH
#define B3OFIHFT_PANEL_MQH

#include "Config.mqh"

class CB3Panel
  {
private:
   string m_prefix;
   bool   m_minimized;
   bool   m_enabled;
   int    m_x, m_y;

   string Name(const string suffix) const { return m_prefix+suffix; }

   void CreateLabel(const string suffix, const int x, const int y, const string text, const color clr)
     {
      string name = Name(suffix);
      if(ObjectFind(0,name)<0)
        {
         ObjectCreate(0,name,OBJ_LABEL,0,0,0);
         ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
         ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
         ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
         ObjectSetInteger(0,name,OBJPROP_FONTSIZE,8);
         ObjectSetString(0,name,OBJPROP_FONT,"Consolas");
         ObjectSetInteger(0,name,OBJPROP_BACK,false);
         ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
        }
      ObjectSetString(0,name,OBJPROP_TEXT,text);
      ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
     }

public:
   void Init(const string symbol, const ulong magic, const bool enabled, const int x=10, const int y=20)
     {
      m_prefix = StringFormat("B3OFIHFT_%s_%I64u_", symbol, magic);
      m_minimized = false;
      m_enabled = enabled;
      m_x = x; m_y = y;

      if(!m_enabled) return;
      string btn = Name("btn_min");
      if(ObjectFind(0,btn)<0)
        {
         ObjectCreate(0,btn,OBJ_BUTTON,0,0,0);
         ObjectSetInteger(0,btn,OBJPROP_CORNER,CORNER_LEFT_UPPER);
         ObjectSetInteger(0,btn,OBJPROP_XDISTANCE,m_x);
         ObjectSetInteger(0,btn,OBJPROP_YDISTANCE,m_y-18);
         ObjectSetInteger(0,btn,OBJPROP_XSIZE,60);
         ObjectSetInteger(0,btn,OBJPROP_YSIZE,16);
         ObjectSetString(0,btn,OBJPROP_TEXT,"_/[]");
         ObjectSetInteger(0,btn,OBJPROP_SELECTABLE,false);
        }
     }

   void Deinit()
     {
      ObjectsDeleteAll(0, m_prefix);
     }

   bool HandleChartEvent(const int id, const string sparam)
     {
      if(id==CHARTEVENT_OBJECT_CLICK && sparam==Name("btn_min"))
        {
         m_minimized = !m_minimized;
         ObjectSetInteger(0,Name("btn_min"),OBJPROP_SELECTED,false);
         if(m_minimized)
            for(int i=1;i<=6;i++) ObjectDelete(0, Name("l"+(string)i));
         return true;
        }
      return false;
     }

   // Atualizacao leve, chamada apenas em OnTimer.
   void Update(const string state_name, const string capability_name, const double spread, const double max_spread,
               const ENUM_B3_REGIME regime, const double long_score, const double short_score,
               const double pos_volume, const ENUM_B3_SIDE pos_side, const double net_pnl_day,
               const int trades_today, const double win_rate, const string block_reason)
     {
      if(!m_enabled) return;
      if(m_minimized)
         return;
      int y = m_y;
      CreateLabel("l1", m_x, y, StringFormat("B3_OFI_HFT | Estado: %s | Dados: %s", state_name, capability_name), clrWhite); y+=14;
      CreateLabel("l2", m_x, y, StringFormat("Spread: %.1f / %.1f ticks", spread, max_spread),
                  spread>max_spread?clrRed:clrLimeGreen); y+=14;
      CreateLabel("l3", m_x, y, StringFormat("Regime: %d | LongScore=%.2f ShortScore=%.2f", (int)regime, long_score, short_score), clrSilver); y+=14;
      CreateLabel("l4", m_x, y, StringFormat("Posicao: %s vol=%.2f", pos_side==B3_SIDE_BUY?"COMPRA":(pos_side==B3_SIDE_SELL?"VENDA":"-"), pos_volume), clrSilver); y+=14;
      CreateLabel("l5", m_x, y, StringFormat("PnL dia: %.2f | Trades: %d | WinRate: %.1f%%", net_pnl_day, trades_today, win_rate*100.0),
                  net_pnl_day<0?clrOrange:clrLimeGreen); y+=14;
      CreateLabel("l6", m_x, y, StringFormat("Ultimo bloqueio: %s", block_reason), clrYellow);
     }
  };

#endif // B3OFIHFT_PANEL_MQH
