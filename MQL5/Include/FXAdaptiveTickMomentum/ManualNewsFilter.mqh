//+------------------------------------------------------------------+
//|                                             ManualNewsFilter.mqh  |
//|  Bloqueio manual via CSV (sem API de noticias online). 04 §11,  |
//|  05 §7. Colunas: start_time,end_time,reason,symbols,             |
//|  timezone_server (HH:MM, horario do servidor).                   |
//+------------------------------------------------------------------+
#ifndef FXATM_MANUALNEWSFILTER_MQH
#define FXATM_MANUALNEWSFILTER_MQH

#include "Config.mqh"

struct SFXNewsWindow
  {
   int    start_min;
   int    end_min;
   string reason;
   string symbols;   // vazio = todos os simbolos
  };

class CFXManualNewsFilter
  {
private:
   SFXNewsWindow m_rows[];
   bool          m_loaded_ok;
   string        m_last_error;

   int ParseHHMM(const string s) const
     {
      if(StringLen(s)<4) return -1;
      int h=(int)StringToInteger(StringSubstr(s,0,2));
      int m=(int)StringToInteger(StringSubstr(s,3,2));
      if(h<0||h>23||m<0||m>59) return -1;
      return h*60+m;
     }

public:
   void Init() { ArrayResize(m_rows,0); m_loaded_ok=true; m_last_error=""; }

   bool LoadedOk() const { return m_loaded_ok; }
   string LastError() const { return m_last_error; }
   int RowCount() const { return ArraySize(m_rows); }

   // Retorna false (e preenche LastError) se o arquivo existir mas estiver
   // malformado - bloqueia apenas quando o filtro estiver habilitado, nunca
   // falha silenciosamente.
   bool LoadFromFile(const string path)
     {
      ArrayResize(m_rows,0);
      m_loaded_ok = true;
      m_last_error = "";

      if(!FileIsExist(path))
        {
         m_last_error = "arquivo nao encontrado: "+path;
         return true; // sem arquivo = sem bloqueio manual, nao e erro fatal
        }

      int h = FileOpen(path, FILE_READ|FILE_CSV|FILE_ANSI, ',');
      if(h==INVALID_HANDLE)
        {
         m_loaded_ok = false;
         m_last_error = StringFormat("falha ao abrir %s erro=%d", path, GetLastError());
         return false;
        }

      bool header_skipped = false;
      int line_no = 0;
      while(!FileIsEnding(h))
        {
         string start_s = FileReadString(h);
         if(start_s=="" && FileIsEnding(h))
            break;
         string end_s     = FileReadString(h);
         string reason     = FileReadString(h);
         string symbols    = FileReadString(h);
         string tz          = FileReadString(h);
         line_no++;

         if(!header_skipped)
           {
            header_skipped = true;
            if(StringCompare(start_s,"start_time",false)==0)
               continue; // linha de cabecalho
           }

         int sm = ParseHHMM(start_s);
         int em = ParseHHMM(end_s);
         if(sm<0 || em<0)
           {
            m_loaded_ok = false;
            m_last_error = StringFormat("linha %d invalida: start=%s end=%s", line_no, start_s, end_s);
            continue;
           }
         int sz = ArraySize(m_rows);
         ArrayResize(m_rows, sz+1);
         m_rows[sz].start_min = sm;
         m_rows[sz].end_min = em;
         m_rows[sz].reason = reason;
         m_rows[sz].symbols = symbols;
        }
      FileClose(h);
      return m_loaded_ok;
     }

   bool IsBlocked(const datetime server_now, const string symbol, string &reason_out) const
     {
      reason_out = "";
      MqlDateTime d; TimeToStruct(server_now, d);
      int now_min = d.hour*60+d.min;
      int n = ArraySize(m_rows);
      for(int i=0;i<n;i++)
        {
         bool symbol_matches = (m_rows[i].symbols=="") || (StringFind(m_rows[i].symbols, symbol)>=0);
         if(!symbol_matches) continue;
         bool in_window = (m_rows[i].start_min<=m_rows[i].end_min) ?
                           (now_min>=m_rows[i].start_min && now_min<=m_rows[i].end_min) :
                           (now_min>=m_rows[i].start_min || now_min<=m_rows[i].end_min);
         if(in_window)
           {
            reason_out = m_rows[i].reason;
            return true;
           }
        }
      return false;
     }
  };

#endif // FXATM_MANUALNEWSFILTER_MQH
